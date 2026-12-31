import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:modori/features/call/presentation/call_controller.dart';
import 'package:modori/features/call/presentation/call_entry.dart';
import 'package:modori/features/chat/domain/voice.dart';
import 'package:modori/features/chat/presentation/assistant_face.dart';
import 'package:modori/core/assistant.dart';

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/overview_controller.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/layout.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/skeleton.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/reveal.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/core/ui/widgets.dart';
import 'package:modori/features/chat/domain/commands.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/bubble_flight.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/chat/presentation/command_bar.dart';
import 'package:modori/features/chat/presentation/composer_files.dart';
import 'package:modori/features/chat/presentation/keyboard_swipe.dart';
import 'package:modori/features/chat/presentation/message.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/chat/presentation/rich_message.dart';
import 'package:modori/features/chat/presentation/skill_tags.dart';
import 'package:modori/features/chat/presentation/voice_input.dart';
import 'package:modori/features/chat/presentation/work_thread.dart';
import 'package:modori/features/chat/presentation/voice_wave.dart';
import 'package:modori/features/navigation/presentation/reveal_drawer.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';
import 'package:modori/features/tasks/presentation/tasks_panel.dart';
import 'package:modori/features/settings/presentation/update_banner.dart';
import 'package:modori/features/settings/presentation/server_update.dart';

// Legacy app requests remain readable above the main room.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.layout, required this.onMenu, this.onBoard, this.tasks});

  /// The way to the work that was handed over: a button for its panel, or a badge and a sheet.
  final TasksEntry? tasks;
  final VoidCallback? onBoard;
  final WindowLayout layout;
  final VoidCallback? onMenu;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> with SingleTickerProviderStateMixin {
  // Absent around conversations opened outside the shell, which have no face.
  FaceScopeState? _face;
  final _surface = GlobalKey(), _field = GlobalKey();
  final _tray = GlobalKey(), _history = GlobalKey(), _composer = GlobalKey();
  final _previews = List.generate(10, (_) => GlobalKey());
  var _pill = GlobalKey();
  late final AnimationController _clock = AnimationController(vsync: this, duration: Motion.paced(Motion.page))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _clock.value == 1 && mounted) setState(() => _flight = null);
    });
  late final _reveal = _clock.drive(CurveTween(curve: const Interval(.46, .92, curve: Curves.easeOut)));
  BubbleFlight? _flight;
  ChatMessage? _outgoing;
  String? _status, _sentId;
  List<ImageProvider> _localPhotos = const [];
  int? _latest;

  late final CallController _call = ref.read(appProvider).call;
  late bool _calling = _call.active;
  void _callChanged() {
    if (_calling != _call.active) setState(() => _calling = _call.active);
  }

  final _delays = <String, Duration>{};
  Duration? _lastReplyStart;

  Future<void> _send() async {
    final s = readApp(context);
    _launch(s);
    final error = await s.chat.sendDraft();
    if (!mounted || error == null) return;
    setState(_discardOutgoing);
    showNotice(context, error.startsWith('전송 대기 중') ? error : '보내지 못했어요. 쓴 글은 그대로 있어요. $error');
  }

  void _discardOutgoing() {
    if (_flight?.mine == true) _flight = null;
    _outgoing = null;
    _localPhotos = const [];
  }

  void _launch(AppState s) {
    final motion = s.settings.sendMotion && !Motion.still(context);
    final scrolled = _scroll.hasClients && _scroll.offset > 0;
    // Settle the list before the overlay measures its landing position.
    if (scrolled) _scroll.jumpTo(0);
    if (s.chat.conversations == null) return;
    final text = s.chat.draft.trim();
    final photos = <PhotoOrigin>[];
    final docs = <FileOrigin>[];
    final files = <Json>[];
    final tray = bubbleBounds(_surface, _tray);
    final labels = draftLabels(s.chat.attachments);
    for (final (i, file) in s.chat.attachments.indexed) {
      final image = draftPhoto(file);
      final bounds = bubbleBounds(_surface, _previews[i]);
      final from = bounds != null && (tray == null || bounds.overlaps(tray)) ? bounds : tray;
      if (from == null) continue;
      if (image != null) {
        final x = from.left.clamp(tray!.left, tray.right - tray.height);
        photos.add((image: image, from: Rect.fromLTWH(x, tray.top, tray.height, tray.height)));
      } else {
        docs.add((name: labels[i], from: from, target: GlobalKey()));
      }
      files.add({
        'filename': file.name,
        'contentType': image != null
            ? 'image/*'
            : file.name.toLowerCase().endsWith('.mp4')
            ? 'video/mp4'
            : 'application/octet-stream',
      });
    }
    // A local, non-interactive tile supplies the final layout immediately, even
    // on slow uploads. It never enters the conversation, receipts or history.
    _sentId = null;
    _localPhotos = [for (final photo in photos.take(3)) photo.image];
    _outgoing = ChatMessage.fromJson({
      'seq': -1,
      'id': 'sending-${s.chat.roomId}',
      'channelId': s.chat.roomId,
      'text': text,
      'author': 'owner',
      'timestamp': s.now().toIso8601String(),
      'reactions': const <String>[],
      'attachments': files,
      'replyPreview': s.chat.quote?.preview,
    });
    if (!motion) return;
    final draft = text.isEmpty ? null : draftOrigin(_surface, _field, s.chat.draft);
    final last = _tiles[s.chat.messages.firstOrNull?.seq];
    final before = last == null || scrolled ? null : bubbleBounds(_history, last);
    final anchor = before == null ? null : last?.currentContext?.findRenderObject();
    final from = draft?.bounds ?? photos.firstOrNull?.from ?? docs.firstOrNull?.from ?? bubbleBounds(_surface, _field);
    if (from == null) return;
    final composer = bubbleBounds(_surface, _composer);
    _flight = BubbleFlight(
      from: from,
      label: text.isEmpty ? draftLabels(s.chat.attachments).first : text,
      draft: draft,
      previous: anchor is RenderBox && before != null ? (box: anchor, top: before.top) : null,
      wrapWidth: composer == null ? null : (composer.width - ownerIndent - ownerInsets.horizontal).clamp(1.0, double.infinity),
      composerHeight: composer?.height,
      mine: true,
      fileOnly: text.isEmpty,
      photos: photos.take(3).toList(),
      docs: docs,
      messageId: _outgoing!.id,
    );
    _clock.duration = sendDuration;
    _clock.forward(from: 0);
  }

  // Run before replacing the previous capsule. Only newer sequence numbers
  // qualify: opening a room or paging backwards never animates history.
  void _arrivals(AppState s) {
    _delays.clear();
    _readArrivals(s);
    // A previous capsule may still be fading out in AnimatedSwitcher.
    if (!_shownCapsule && _capsule) _pill = GlobalKey();
    _shownCapsule = _capsule;
  }

  // Stays above the composer, also while older messages are read.
  bool get _capsule => _status != null || _thinking;

  /// A reply will come and has no word yet. The capsule shows it, so that the
  /// conversation moves only for the reply itself.
  bool _thinking = false;
  bool _shownCapsule = false;

  /// What the hub calls writing a reply, for apps that do not show it as it is written.
  static const _writingStatus = '답을 쓰는 중이에요';

  void _readArrivals(AppState s) {
    if (s.chat.loadingRoom) {
      // A server switch can reuse the same room id. Discard all old page data.
      _reading = null;
      _pending = 0;
      _latest = null;
      _edge = null;
      _status = null;
      _thinking = false;
      return;
    }
    final last = _latest;
    _latest = s.chat.messages.firstOrNull?.seq ?? 0;
    final fresh = last == null || last == _latest ? const <ChatMessage>[] : s.chat.messages.takeWhile((m) => m.seq > last).toList();
    final prior = _status;
    final thought = _thinking;
    final reply = s.chat.reply;
    // A capsule that comes during the send would move the place it lands on.
    _thinking = reply != null && !reply.worded && _flight?.mine != true;
    // The reply itself is seen while it is written.
    final said = s.chat.room?.status;
    final newest = s.chat.messages.firstOrNull;
    // The steps of handed-over work end with the same words.
    final seen = (reply != null && said == _writingStatus) || (newest != null && newest.steps.lastOrNull == said);
    final status = seen ? null : said;
    final edited = newest != null && newest.id == _edge?.id && newest.text != _edge?.text;
    _edge = newest;
    if (last != null && !s.chat.alerts && (fresh.isNotEmpty || edited || status != prior)) {
      if (fresh.any((m) => m.mine)) {
        _follow(force: true);
      } else if (_away) {
        _pending += fresh.length;
      } else {
        _follow();
      }
    }
    _status = status;
    if (_outgoing case final draft?) {
      // chat.updated can supersede the POST refresh before its page arrives.
      // Keep the local tile until the echo, explicit failure, or a room change.
      final sent = fresh.where((m) => m.mine && m.text == draft.text && m.room == draft.room).firstOrNull;
      if (sent != null) {
        _sentId = sent.id;
        if (_flight?.mine == true) _flight!.messageId = sent.id;
        _outgoing = null;
      } else if (draft.room != s.chat.roomId) {
        _discardOutgoing();
      }
    }
    if (last == null || s.chat.alerts || Motion.still(context)) {
      _flight = null;
      return;
    }
    // The first words come out of the capsule like a whole reply does.
    if (reply != null && reply.worded && thought && !_capsule && !_away) {
      return _open(bubbleBounds(_surface, _pill), prior, _writingKey(reply.turn));
    }
    // At height zero a group of SizeTransitions fits the entire backlog
    // into one viewport, starting every photo decoder on the first frame.
    if (fresh.isEmpty || _away || fresh.length > 3) return;
    final replies = fresh.reversed.where((m) => !m.mine && !s.chat.written.containsKey(m.id));
    // Both morphs share the clock. A fast reply can use its normal entrance
    // without restarting an outgoing paragraph mid-flight.
    final morph = _flight?.mine != true && (prior != null || thought) && !_capsule && !_away && replies.isNotEmpty;
    final from = morph ? bubbleBounds(_surface, _pill) : null;
    final now = WidgetsBinding.instance.currentFrameTimeStamp;
    for (final m in replies) {
      // Keep short bursts in order across separate stream updates too. A
      // morph reveals its text later than a plain arrival.
      final gap = (_lastReplyStart ?? Duration.zero) + const Duration(milliseconds: 65) - now;
      final delay = Duration(milliseconds: gap.inMilliseconds.clamp(0, 270));
      _delays[m.id] = delay;
      _lastReplyStart = now + (from != null && m == replies.first ? const Duration(milliseconds: 145) : delay);
    }
    if (from != null) _open(from, prior, replies.first.id);
  }

  /// The capsule turns into the item with this key.
  void _open(Rect? from, String? label, String key) {
    if (from == null) return;
    _flight = BubbleFlight(from: from, label: label ?? '', mine: false, messageId: key);
    _clock.duration = Motion.paced(Motion.page);
    _clock.forward(from: 0);
  }

  // Messages already on screen when this screen first had data; only ones arriving later animate in,
  // so opening the tab, scrolling back and fold/unfold stay still.
  Set<String>? _seen;
  final _scroll = _NewestController();
  static const _nearBottom = _NewestPosition.nearBottom;
  bool _away = false, _alertsList = false, _showArrow = false;
  int _pending = 0;
  ChatMessage? _edge;
  List<ChatMessage>? _reading;
  bool _following = false;

  // The list is reversed. Inserting even a single tile below the viewport
  // moves every visible line. Keep that end stable until the reader returns,
  // while still taking edits to older cards and pages loaded above them.
  List<ChatMessage> _timelineMessages(List<ChatMessage> live) {
    final held = _reading;
    if (held == null || held.isEmpty || live.isEmpty) return live;
    final boundary = held.first;
    if (live.first.seq == boundary.seq && live.first.text == boundary.text && live.length >= held.length) return live;
    final current = {for (final message in live) message.seq: message};
    return [
      boundary,
      for (final message in held.skip(1)) current[message.seq] ?? message,
      ...live.where((message) => message.seq < held.last.seq),
    ];
  }

  void _follow({bool force = false}) {
    if (!_scroll.hasClients || _scroll.offset <= 0 || _following) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.offset > 0 && (force || !_away)) _toBottom();
    });
  }

  final _viewport = GlobalKey();
  final _tiles = <int, GlobalKey>{};
  double _topInset = 0, _underlay = 0;
  // The list scrolls under the header and the composer.
  EdgeInsets _covered() => EdgeInsets.only(top: _topInset, bottom: _underlay);
  bool _measuring = false;

  // ListView prebuilds offscreen children. Only acknowledge tiles that actually
  // intersect the unobscured part of the current conversation after layout.
  void _checkVisible() {
    if (_measuring) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (!mounted || ModalRoute.isCurrentOf(context) != true || DrawerCover.of(context)) return;
      final viewport = _viewport.currentContext?.findRenderObject() as RenderBox?;
      if (viewport == null || !viewport.hasSize) return;
      final state = readApp(context);
      final room = state.chat.room;
      if (room == null || !state.chat.tracksReads(room) || state.chat.loadingRoom || state.chat.chatError != null || !_scroll.hasClients) {
        return;
      }
      final opening = state.chat.takeRoomOpen(room.id);
      if (!state.chat.unread(room)) return;
      // PageStorage can restore a position far from the newest item. Only on
      // explicit entry, show it, then measure the laid-out tiles on the next frame.
      if (opening && _scroll.offset > 0) {
        _scroll.jumpTo(0);
        return;
      }
      final seen = state.chat.seenThrough(room);
      for (final m in state.chat.messages) {
        if (m.seq <= seen) break;
        if (m.mine || m.room != room.id) continue;
        final tile = _tiles[m.seq]?.currentContext?.findRenderObject() as RenderBox?;
        if (tile == null || !tile.attached || !tile.hasSize) continue;
        final top = tile.localToGlobal(Offset.zero, ancestor: viewport).dy;
        if (top + tile.size.height > _topInset + 16 && top < viewport.size.height - 8) {
          state.chat.sawMessage(room.id, m.seq);
          break;
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _call.addListener(_callChanged);
    _app = readApp(context)..revealMessage = _showMessage;
    if (isMac) _app!.jumpChat = _jumpChat;
    _scroll.addListener(_scrolled);
  }

  // An opened conversation fades in from nothing. Its first frames, which show
  // next to none of it, share the work: the frame around the messages, then the
  // messages on screen, then those the list prepares beyond its edges.
  _Opening _opening = _Opening.frame;
  bool _advancing = false;

  void _advance(AppState s) {
    if (_opening == _Opening.done) return;
    if (Motion.of(context, Motion.quick) == Duration.zero) _opening = _Opening.done;
    // The empty list is there while the messages load.
    if (s.chat.loadingRoom) {
      _opening = _Opening.onScreen;
      return;
    }
    if (_advancing) return;
    _advancing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _advancing = false;
      if (!mounted) return;
      // Restoring PageStorage does not emit a scroll event.
      if (_scroll.hasClients) _scrolled();
      if (_opening != _Opening.done) setState(() => _opening = _Opening.values[_opening.index + 1]);
    });
  }

  AppState? _app;

  // Tiles far back are not laid out yet, so their place is found by walking there.
  Future<void> _revealMessage(int seq) async {
    // A conversation that was just opened has no list in its first frames.
    for (var frame = 0; frame < 120 && mounted && (_opening != _Opening.done || !_scroll.hasClients); frame++) {
      await WidgetsBinding.instance.endOfFrame;
    }
    for (var step = 0; step < 400 && mounted && _scroll.hasClients; step++) {
      final tile = _tiles[seq]?.currentContext;
      if (tile != null && tile.mounted) {
        return Scrollable.ensureVisible(tile, alignment: .5, duration: Motion.of(tile, Motion.page), curve: Motion.move);
      }
      final at = _scroll.position;
      if (at.pixels >= at.maxScrollExtent) return;
      _scroll.jumpTo((at.pixels + at.viewportDimension * .8).clamp(0.0, at.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _showMessage(int seq) => unawaited(_revealMessage(seq));
  void _jumpChat(bool top) {
    if (!mounted || !_scroll.hasClients) return;
    if (top == _alertsList) {
      _toBottom();
      return;
    }
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
  }

  void _scrolled() {
    _checkVisible();
    if (!_scroll.hasClients) return;
    _shrinkFace();
    final threshold = _alertsList ? 240.0 : _nearBottom;
    final away = _scroll.offset > threshold || (_pending > 0 && _scroll.offset > .5);
    final arrow = _scroll.offset > 240;
    if (away == _away && arrow == _showArrow) return;
    setState(() {
      _showArrow = arrow;
      if (away == _away) return;
      _away = away;
      _reading = away && !_alertsList ? readApp(context).chat.messages : null;
      if (!away) _pending = 0;
    });
  }

  // Reading back shrinks the face. The inset above the oldest message shrinks
  // with it, so a conversation too short to absorb that keeps the large face:
  // otherwise its end would move away from under the reader's finger.
  bool _shrinks = false;
  void _shrinkFace() {
    final face = _face;
    if (face == null || !_home || _scroll.position.outOfRange) return;
    final offset = _scroll.offset;
    if (offset <= 0) {
      _shrinks = false;
    } else if (!_shrinks) {
      final (large, small) = _homeInsets;
      _shrinks = _scroll.position.maxScrollExtent >= faceTravel + large - small;
    }
    face.scrolled(_shrinks ? (offset / faceTravel).clamp(0.0, 1.0) : 0);
  }

  bool get _home {
    final chat = readApp(context).chat;
    return chat.roomId == 'chat' && chat.conversations != null;
  }

  // The Mac face overlaps the toolbar above this pane.
  (double, double) get _homeInsets => isMac ? (44.0, 12.0) : (104.0, 76.0);
  double _homeInset(double collapse) => lerpDouble(_homeInsets.$1, _homeInsets.$2, collapse)!;

  @override
  void dispose() {
    _flight = null;
    if (_app?.jumpChat == _jumpChat) _app?.jumpChat = null;
    if (_app?.revealMessage == _showMessage) _app?.revealMessage = null;
    _call.removeListener(_callChanged);
    imageCache.clear();
    _clock.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _toBottom() async {
    if (!_scroll.hasClients || _following) return;
    final duration = Motion.of(context, Motion.page);
    if (duration == Duration.zero) {
      _scroll.jumpTo(0);
      return;
    }
    _following = true;
    try {
      await _scroll.animateTo(0, duration: duration, curve: Motion.move);
    } finally {
      _following = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(foregroundProvider);
    ref.watch(chatProvider);
    ref.watch(overviewProvider);
    ref.watch(updateProvider.select(showsBanner));
    ref.watch(serverUpdateProvider.select((v) => v.notify));
    return LayoutBuilder(builder: _buildChat);
  }

  Widget _buildChat(BuildContext context, BoxConstraints bounds) {
    final s = readApp(context);
    final layout = widget.layout;
    _alertsList = s.chat.alerts;
    final visible = TickerMode.valuesOf(context).enabled;
    final home = _home;
    final face = _face = FaceScope.maybeOf(context);
    if (visible) _arrivals(s);
    final work = s.chat.room?.state == null ? null : s.chat.room;
    final thread = s.chat.room?.forum != null || work != null;
    final onMenu = widget.onBoard ?? (thread ? s.chat.backToParent : widget.onMenu);
    // A Mac window can have a narrow conversation next to a persistent sidebar.
    // Size both the list and composer from the space left in this pane.
    final edge = isMac ? (bounds.maxWidth * .045).clamp(12.0, 32.0) : layout.edge;
    // The list scrolls under the status bar. Keep the header height and
    // side controls fixed, leaving the center for the assistant.
    final status = MediaQuery.paddingOf(context).top;
    // The scaffold has already removed the IME and tab bar. On a short landscape
    // window let the keyboard temporarily take the floating header's space.
    // The conversation runs on under the system's navigation, the composer stays above it.
    final navigation = MediaQuery.paddingOf(context).bottom;
    final available = bounds.maxHeight - status - navigation;
    final hasTray = !s.chat.sending && s.chat.attachments.isNotEmpty;
    final cramped = available < 230 + (hasTray ? 82 : 0) + (s.chat.quote != null ? 48 : 0);
    // Ordinary Mac channels share the window toolbar. Embedded conversations
    // still need a return button for individual forum posts.
    final headerHeight = isMac
        ? (thread ? 56.0 : 12.0)
        : layout.lowHeight
        ? 76.0
        : 88.0;
    final callable = home && context.assistant.call && s.call.available;
    final still = kAlwaysCompleteAnimation;
    final motion = home && !cramped ? face?.motion ?? still : still;
    double header() => status + (cramped ? 0.0 : home ? _homeInset(face?.value ?? 1) : headerHeight);
    // Moving the banner resizes the list, so it ignores scrolling.
    double bannerTop() => home && !cramped ? status + _homeInset(face?.compact.value ?? 1) : header();
    final roomForBanner = available >= 340;
    final clientBanner = showsBanner(s.updates.update);
    final banner = roomForBanner && (clientBanner || (s.inHomeChannel && ref.read(serverUpdateProvider).notify));
    return Stack(
      key: _surface,
      children: [
        Column(
          children: [
            if (roomForBanner) ...[
              () {
                final duration = Motion.of(context, Motion.standard);
                final bannerChild = !banner
                    ? const SizedBox(width: double.infinity)
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: AnimatedBuilder(
                            animation: face?.compact ?? still,
                            builder: (_, child) => Padding(
                              padding: EdgeInsets.fromLTRB(edge, bannerTop(), edge, 4),
                              child: child,
                            ),
                            child: clientBanner ? const UpdateBanner() : const ServerUpdateTile(banner: true),
                          ),
                        ),
                      );
                return duration == Duration.zero
                    ? bannerChild
                    : AnimatedSize(duration: duration, curve: Motion.move, child: bannerChild);
              }(),
            ],
            Expanded(
              child: LayoutBuilder(
                // Scroll underneath the buttons. Only the start of the list needs
                // clearance, and a visible update banner already provides it.
                builder: (context, panel) => Column(
                  children: [
                    if (visible) _timeline(s, panel.maxHeight, banner ? () => 8 : header, motion, edge) else const Spacer(),
                    _composerArea(s, cramped, panel.maxHeight - navigation, edge, navigation),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_flight case final flight?)
          Positioned.fill(
            child: FlightLayer(key: ObjectKey(flight), flight: flight, surface: _surface, clock: _clock),
          ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AnimatedBuilder(
            animation: motion,
            builder: (_, child) => SizedBox(height: header() * .78, child: child),
            child: const EdgeShade.top(key: ValueKey('chat-top-fade')),
          ),
        ),
        if (work != null && (isMac || !cramped))
          Positioned(
            top: isMac ? 7 : status + (layout.lowHeight ? 6 : 10),
            left: isMac ? 54 : 66,
            right: 12,
            height: isMac ? 34 : 44,
            child: WorkHeader(work),
          ),
        if (isMac && thread)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  FloatCircle(
                    size: 34,
                    tooltip: work != null ? '대화로' : '목록으로',
                    onTap: onMenu,
                    child: const Icon(Symbols.arrow_back, size: 18),
                  ),
                  const SizedBox(width: 8),
                  if (work == null)
                    Flexible(
                      child: _Capsule(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                        child: Text(
                          s.chat.roomId == 'chat'
                              ? context.assistant.name
                              : s.chat.room?.title ?? s.boards.currentSpace?.title ?? context.assistant.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (!isMac && !cramped && home)
          Positioned(
            key: const ValueKey("character-header"),
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedBuilder(
              animation: motion,
              builder: (_, _) {
                final collapse = face?.value ?? 1;
                final size = faceSize(collapse);
                // The small face lines up with the buttons beside it.
                final center = lerpDouble(46, layout.lowHeight ? 28 : 32, collapse)!;
                return Padding(
                  padding: EdgeInsets.only(top: status + center - AssistantFace.box(size) / 2),
                  child: Center(child: AssistantFace(size: size)),
                );
              },
            ),
          ),
        if (widget.tasks case final tasks? when !isMac && !cramped && !tasks.docked)
          Positioned(
            top: status + 76,
            bottom: 140 + navigation,
            right: 0,
            width: 20,
            child: TasksEdgeSwipe(onOpen: tasks.onTap),
          ),
        if (!isMac && !cramped && work == null)
          Positioned(
            top: status + (layout.lowHeight ? 6 : 10),
            right: 12,
            child: Row(
              spacing: 8,
              children: [
                if (widget.tasks case final tasks?)
                  tasks.docked ? TasksButton(open: tasks.open, onTap: tasks.onTap) : TasksBadge(onTap: tasks.onTap, narrow: callable && bounds.maxWidth < 400),
                if (callable) const CallButton(),
              ],
            ),
          ),
        if (!isMac && !cramped && onMenu != null) ...[
          Positioned(
            top: status + (layout.lowHeight ? 6 : 10),
            left: 12,
            child: thread || widget.onBoard != null
                ? FloatCircle(
                    size: 44,
                    onTap: onMenu,
                    tooltip: widget.onBoard != null
                        ? '화면으로'
                        : work != null
                        ? '대화로'
                        : '글 목록으로',
                    child: const Icon(Symbols.arrow_back),
                  )
                : MenuCircle(onTap: onMenu),
          ),
        ],
      ],
    );
  }

  Widget _timeline(AppState s, double panelHeight, double Function() inset, Listenable motion, double edge) {
    String? notice;
    if (_pending > 0) {
      notice = '새 메시지 $_pending개';
    } else if (_reading != null && _reading!.firstOrNull?.text != _edge?.text) {
      notice = '메시지 수정됨';
    }
    final showJump = _showArrow || notice != null;
    final topInset = _topInset = inset();
    _advance(s);
    if (s.repository is OwnerReads && ModalRoute.isCurrentOf(context) == true && !DrawerCover.of(context)) _checkVisible();
    return Expanded(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Stack(
            key: _viewport,
            children: [
              LayoutBuilder(
                builder: (context, viewport) {
                  // The Column already laid out the footer, including a multiline draft, quote and files.
                  // Paint through that exact height, while keeping the same scroll limits and hit area.
                  final underlay = _underlay = s.chat.alerts
                      ? 0.0
                      : (panelHeight - viewport.maxHeight).clamp(0.0, panelHeight);
                  _scroll.covered = underlay;
                  if (_opening == _Opening.frame) return const SizedBox.expand();
                  final children = _animated(_thread(context, s, viewport.maxHeight - topInset)).reversed.toList();
                  return OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: viewport.maxHeight + underlay,
                    maxHeight: viewport.maxHeight + underlay,
                    child: RefreshIndicator(
                      onRefresh: s.refresh,
                      child: HistoryShift(
                        key: _history,
                        flight: _flight,
                        clock: _clock,
                        // In a reversed list the top inset lies past the oldest
                        // message, so changing it never moves what is on screen.
                        child: AnimatedBuilder(
                          animation: motion,
                          builder: (_, _) => CoveredEdges(
                            covered: _covered,
                            child: FadeWhenReady(
                              ready: !s.chat.loadingRoom,
                              // A swipe down closes the keyboard and still scrolls to older messages.
                              child: KeyboardSwipeDismiss(
                                child: ListView(
                                  key: PageStorageKey(s.chat.roomId),
                                  controller: _scroll,
                                  reverse: !s.chat.alerts,
                                  scrollCacheExtent: _opening == _Opening.onScreen ? const ScrollCacheExtent.pixels(0) : null,
                                  padding: EdgeInsets.fromLTRB(edge, _topInset = inset(), edge, s.chat.alerts ? 16 : underlay),
                                  children: children,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              // Only a room with nothing to show yet. A cached room opens on its messages.
              Positioned.fill(
                top: topInset,
                left: edge,
                right: edge,
                bottom: 8,
                child: IgnorePointer(
                  child: AnimatedSwitcher(
                    duration: Motion.of(context, Motion.quick),
                    child: s.chat.loadingRoom
                        ? Skeleton(
                            key: const ValueKey('chat-skeleton'),
                            shape: SkeletonShape.bubbles,
                            label: '메시지 불러오는 중',
                            fromBottom: !s.chat.alerts,
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
              Positioned(
                right: edge,
                bottom: 8,
                child: IgnorePointer(
                  ignoring: !showJump,
                  child: AnimatedScale(
                    scale: showJump ? 1 : 0.9,
                    duration: Motion.of(context, Motion.quick),
                    curve: Motion.move,
                    child: AnimatedOpacity(
                      opacity: showJump ? 1 : 0,
                      duration: Motion.of(context, Motion.quick),
                      child: notice != null
                          ? FilledButton.icon(
                              key: const ValueKey('to-bottom'),
                              iconAlignment: IconAlignment.end,
                              onPressed: _toBottom,
                              icon: const Icon(Symbols.arrow_downward, size: 18),
                              label: Text(notice),
                            )
                          : FloatCircle(
                              key: const ValueKey('to-bottom'),
                              size: 44,
                              onTap: _toBottom,
                              tooltip: shortcutHint(s.chat.alerts ? '최신 알림' : '맨 아래로', s.chat.alerts ? '↑' : '↓'),
                              child: Icon(s.chat.alerts ? Symbols.arrow_upward : Symbols.arrow_downward),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentTray(AppState s, double trayHeight) {
    final labels = draftLabels(s.chat.attachments);
    return SizedBox(
      key: _tray,
      height: trayHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          for (final (i, f) in s.chat.attachments.indexed)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: switch (draftPhoto(f)) {
                final image? => GestureDetector(
                  onTap: () => previewDraft(_previews[i].currentContext!, f, label: labels[i]),
                  child: DraftPhoto(key: _previews[i], image: image, name: labels[i], remove: () => s.chat.removeAttachment(i)),
                ),
                null => Center(
                  child: InputChip(
                    key: _previews[i],
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(labels[i], overflow: TextOverflow.ellipsis),
                    ),
                    onPressed: () => previewDraft(_previews[i].currentContext!, f, label: labels[i]),
                    onDeleted: () => s.chat.removeAttachment(i),
                  ),
                ),
              },
            ),
        ],
      ),
    );
  }

  Widget _composerArea(AppState s, bool cramped, double height, double edge, double navigation) {
    final p = context.palette;
    final layout = widget.layout;
    if (s.chat.readOnly) {
      return Stack(
        children: [
          if (!s.chat.alerts) const Positioned.fill(child: EdgeShade.bottom(key: ValueKey('chat-bottom-fade'))),
          Padding(
            padding: EdgeInsets.only(top: 6, bottom: 6 + navigation),
            child: Center(
              heightFactor: 1,
              child: _Capsule(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.lock, size: 14, color: p.textMuted),
                    const SizedBox(width: 5),
                    Text('읽기 전용', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    final bottomSpace = isMac
        ? 18.0
        : View.of(context).viewInsets.bottom > 0
        ? 8.0
        : layout.phone || layout.portrait
        ? 12.0
        : 20.0;
    final compact = layout.lowHeight || cramped;
    final attached = !s.chat.sending && s.chat.attachments.isNotEmpty;
    final hasPhoto = attached && s.chat.attachments.any((f) => draftPhoto(f) != null);
    final normalTray = hasPhoto ? (compact ? 52.0 : 82.0) : 44.0;
    final trayHeight = attached ? (cramped ? 38.0 : normalTray) : 0.0;
    final quoteHeight = s.chat.quote == null ? 0.0 : (cramped ? 28.0 : 48.0);
    // The flight aims at the layout without them, so sending clears them at once.
    final launching = s.chat.sending || _flight?.mine == true;
    // Reserve room for the fixed controls and the newest message even above a landscape IME.
    final working = !s.chat.alerts && s.chat.conversations != null;
    final capsuleHeight = working && _capsule
        ? math.max(MediaQuery.textScalerOf(context).scale(18) + progressInsets.vertical, compact ? 0.0 : 30.0) + 10
        : 0.0;
    final callHeight = _calling ? CallCapsule.height(context) : 0.0;
    final waiting = s.inHomeChannel && !cramped ? s.chat.waitingWork : const <Room>[];
    final waitingHeight = waiting.isEmpty ? 0.0 : WaitingWork.height(context);
    final space = height - trayHeight - quoteHeight - capsuleHeight - callHeight - waitingHeight - (cramped ? 106 : 174);
    final fieldHeight = space.clamp(26.0, height < 360 ? 64.0 : 220.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (!s.chat.alerts) const Positioned.fill(child: EdgeShade.bottom(key: ValueKey('chat-bottom-fade'))),
        NoticeAnchor(
          covered: DrawerCover.of(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Unfold(
                child: s.chat.alerts
                    ? Padding(padding: EdgeInsets.only(bottom: navigation), child: _Footer(state: s))
                    : s.error != null || s.chat.chatError != null || s.dashboard == null
                    ? _Footer(state: s)
                    : null,
              ),
              Unfold(child: waiting.isEmpty ? null : WaitingWork(waiting)),
              Unfold(
                instant: launching,
                child: switch (s.chat.quote) {
                  final parent? when !s.chat.sending => Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: edge),
                        child: SizedBox(
                          height: quoteHeight,
                          child: _Capsule(
                            padding: const EdgeInsets.only(left: 14),
                            child: Row(
                              children: [
                                Icon(Symbols.reply, color: p.accent),
                                const SizedBox(width: 8),
                                Expanded(child: Text(parent.preview, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                IconButton(
                                  constraints: cramped ? const BoxConstraints.tightFor(width: 36, height: 28) : null,
                                  padding: EdgeInsets.zero,
                                  tooltip: '답장 취소',
                                  onPressed: () => s.chat.replyTo(null),
                                  icon: const Icon(Symbols.close),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _ => null,
                },
              ),
              if (working)
                Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: edge),
                      child: _flight?.mine == false && !_capsule
                          ? const SizedBox(width: double.infinity)
                          : ProgressCapsule(
                              _status,
                              thinking: _thinking,
                              onTap: switch (s.chat.room?.thread) {
                                final id? when s.chat.workThread(id) != null => () => s.chat.openWork(id),
                                _ => null,
                              },
                              anchor: _pill,
                              character: s.chat.roomId == 'chat' && !compact,
                            ),
                    ),
                  ),
                ),
              if (!s.chat.alerts)
                Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Padding(padding: EdgeInsets.symmetric(horizontal: edge), child: const CallCapsule()),
                  ),
                ),
              if (!s.chat.writable && !s.chat.alerts) SizedBox(height: 12 + navigation),
              if (s.chat.writable)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(edge, 4, edge, (cramped ? 2 : bottomSpace) + navigation),
                      child: Composer(
                        shellKey: _composer,
                        sendingFlight: _flight?.mine == true ? _flight : null,
                        clock: _clock,
                        compact: compact,
                        fieldKey: _field,
                        onSend: _send,
                        fieldHeight: fieldHeight,
                        tray: attached ? _attachmentTray(s, trayHeight) : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _animated(List<(String, Widget)> items) {
    final seen = _seen;
    if (seen == null) {
      final state = readApp(context);
      if ((state.requests != null || state.chat.conversations != null) && !state.chat.loadingRoom) _seen = {for (final (k, _) in items) k};
      return [for (final (k, w) in items) Appear(key: ValueKey(k), animate: false, child: w)];
    }
    final out = [
      for (final (k, w) in items)
        Appear(
          key: ValueKey(k),
          animate:
              !seen.contains(k) &&
              k != _flight?.messageId &&
              k != _sentId &&
              k != _outgoing?.id &&
              (w is! MessageTile || _delays.containsKey(k) || w.message.mine || w.message.room == 'alerts'),
          expand: _flight == null && (_delays.containsKey(k) || w is _Writing),
          delay: _delays[k] ?? Duration.zero,
          reveal: k != _flight?.messageId
              ? null
              : _flight!.mine
              ? const AlwaysStoppedAnimation<double>(0)
              : _reveal,
          child: w,
        ),
    ];
    _seen = {for (final (k, _) in items) k};
    return out;
  }

  List<(String, Widget)> _thread(BuildContext context, AppState s, double available) {
    if (s.chat.loadingRoom) return [];
    final now = s.now();
    final reqs = [
      for (final r in s.requests ?? const <AssistantRequest>[])
        if (s.chat.roomId == 'chat' && s.chat.more == null && r.source == 'app') r,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final out = <(String, Widget)>[];
    if (s.requests != null && reqs.isEmpty && s.chat.messages.isEmpty) {
      out.add((
        'empty',
        isMac
            ? ConstrainedBox(
                constraints: BoxConstraints(minHeight: (available - 24).clamp(0, double.infinity)),
                child: MacEmpty(
                  icon: s.chat.alerts ? Symbols.notifications : Symbols.chat_bubble,
                  title: s.chat.alerts
                      ? '아직 알림이 없어요'
                      : s.chat.readOnly
                      ? '아직 대화 기록이 없어요'
                      : '${context.assistant.name}에게 말을 걸어 보세요',
                  detail: !s.chat.writable ? null : '보낸 말은 ${context.assistant.subject} 받아서 여기에 답해요',
                ),
              )
            : s.chat.readOnly
            ? const Center(child: Text('아직 대화 기록이 없어요'))
            : s.chat.alerts
            ? const Center(child: Text('아직 알림이 없어요'))
            : const _Hello(),
      ));
    }
    String? day;
    for (final r in reqs) {
      final d = kstDay(r.at, now);
      if (d != day) {
        out.add(('day-$d', _DayMark(d)));
        day = d;
      }
      out.add(('req-${r.id}', _Bubble(mine: true, text: requestBody(r))));
      if (r.answer != null) {
        out.add(('ans-${r.id}', _Bubble(mine: false, text: r.answer!)));
      } else {
        out.add(('pending-${r.id}', const _Pending()));
      }
    }
    if (s.chat.more != null) {
      out.add((
        'more',
        Center(
          child: TextButton(onPressed: s.chat.older, child: Text(s.chat.alerts ? '이전 알림 보기' : '이전 메시지 보기')),
        ),
      ));
    }
    final messages = _timelineMessages(s.chat.messages);
    // Further back it would move the lines that are being read.
    final reply = s.chat.reply;
    final answering = reply != null && reply.worded && !_away && !s.chat.alerts;
    if (_tiles.length > messages.length + 32) {
      final present = messages.map((m) => m.seq).toSet();
      _tiles.removeWhere((seq, _) => !present.contains(seq));
    }
    void addMessage(ChatMessage m, {bool pending = false, bool beforeReply = false}) {
      final Key key = pending ? ValueKey(m.id) : _tiles.putIfAbsent(m.seq, GlobalKey.new);
      if (m.spoken case final mark? when mark.kind != CallKind.turn) return out.add((m.id, KeyedSubtree(key: key, child: _DayMark(callEdge(m)))));
      // It keeps the place of its draft, also while that still moves in.
      final id = switch (s.chat.written[m.id]) {
        final turn? => _writingKey(turn),
        null => m.id,
      };
      final flight = id == _flight?.messageId ? _flight : null;
      final tile = MessageTile(
        m,
        key: key,
        bubbleKey: flight?.textTarget,
        photoAnchor: flight?.photoTarget,
        fileAnchors: flight == null ? const [] : [for (final doc in flight.docs) doc.target],
        localPhotos: pending || m.id == _sentId ? _localPhotos : const [],
        aboveComposer: !answering && (pending || (!s.chat.alerts && _outgoing == null && m == messages.first)),
        beforeReply: beforeReply,
      );
      out.add((id, pending ? IgnorePointer(child: tile) : tile));
    }

    // Newest first: the message below messages[i] is messages[i - 1].
    for (var i = messages.length - 1; i >= 0; i--) {
      final reply = i > 0 ? !messages[i - 1].mine : answering;
      addMessage(messages[i], beforeReply: !s.chat.alerts && reply && !messages[i].mine);
    }
    if (_outgoing case final pending?) addMessage(pending, pending: true);
    if (answering) {
      final key = _writingKey(reply.turn);
      out.add((key, _Writing(s.chat.writtenIn(s.chat.roomId), anchor: key == _flight?.messageId ? _flight!.textTarget : null)));
    }
    if (s.chat.chatError != null) out.add(('chat-error', _Bubble(mine: false, text: s.chat.chatError!)));
    if (s.error != null) out.add(('error', _Bubble(mine: false, text: s.error!)));
    return out;
  }
}

String _writingKey(int turn) => 'writing-$turn';

enum _Opening { frame, onScreen, done }

/// The words the owner (or the relaying agent) actually asked, without relay boilerplate.
String requestBody(AssistantRequest r) {
  var text = r.text;
  final sep = text.indexOf('\n---\n');
  if (sep >= 0) text = text.substring(sep + 5);
  text = text.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '').trim();
  return text.isEmpty ? r.title : text;
}

/// Jumping back from old messages while a tall one arrives, the sliver asks to
/// move on by the height it had not measured yet. At the newest message the
/// list has to stay there, or the sent message lands off the end.
class _NewestController extends ScrollController {
  /// Height at the newest end that the composer lies over. It is part of the list's padding.
  double covered = 0;

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _NewestPosition(() => covered, physics: physics, context: context, oldPosition: oldPosition, initialPixels: initialScrollOffset, keepScrollOffset: keepScrollOffset);
}

class _NewestPosition extends ScrollPositionWithSingleContext {
  _NewestPosition(this.covered, {required super.physics, required super.context, super.oldPosition, super.initialPixels, super.keepScrollOffset});

  static const nearBottom = 80.0;
  final double Function() covered;
  late double _covered = covered();
  bool _drifted = false;

  @override
  void correctBy(double correction) {
    if (pixels == 0) _drifted = true;
    super.correctBy(correction);
  }

  // The list has to take the correction to lay its tiles out consistently.
  // Only then can the view go back to the end it was resting on.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    // A quote, files or more lines make the composer taller. At the newest
    // message the list moves with it. Further back the lines being read stay.
    final grown = covered() - _covered;
    _covered += grown;
    if (grown != 0 && pixels > nearBottom) {
      correctPixels(pixels + grown);
      super.applyContentDimensions(minScrollExtent, maxScrollExtent);
      return false;
    }
    final settled = super.applyContentDimensions(minScrollExtent, maxScrollExtent);
    if (!_drifted) return settled;
    _drifted = false;
    if (pixels == 0) return settled;
    correctPixels(0);
    return false;
  }
}

class _Hello extends StatelessWidget {
  const _Hello();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 120),
      child: Column(
        children: [
          Text(
            '${context.assistant.name}에게 말을 걸어 보세요',
            textAlign: TextAlign.center,
            style: t.titleMedium!.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '보낸 말은 ${context.assistant.subject} 받아서 여기에 답해요',
            textAlign: TextAlign.center,
            style: t.bodyLarge!.copyWith(color: context.palette.textMuted),
          ),
        ],
      ),
    );
  }
}

/// The reply while it is written, laid out as the message that takes its place.
class _Writing extends StatelessWidget {
  const _Writing(this.text, {this.anchor});
  final ValueNotifier<String> text;
  final Key? anchor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 28, bottom: 12),
    child: KeyedSubtree(
      key: anchor,
      child: ValueListenableBuilder(
        valueListenable: text,
        builder: (context, text, _) => MarkdownText(text, style: bubbleStyle(context).copyWith(color: context.palette.text), streaming: true),
      ),
    ),
  );
}

class _DayMark extends StatelessWidget {
  const _DayMark(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 10),
    child: Center(child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.text});
  final bool mine;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: EdgeInsets.only(bottom: messageGap, left: mine ? 48 : 0, right: mine ? 0 : 48),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (mine)
            Container(
              padding: ownerInsets,
              decoration: BoxDecoration(color: p.userBubble, borderRadius: BorderRadius.circular(bubbleRadius)),
              child: SkillTags(
                text: text,
                color: p.userBubbleText.withValues(alpha: .1),
                child: Text(text, style: bubbleStyle(context).copyWith(color: p.userBubbleText)),
              ),
            )
          else
            RichMessage(
              text,
              style: bubbleStyle(context).copyWith(color: p.text),
            ),
        ],
      ),
    );
  }
}

class _Pending extends StatelessWidget {
  const _Pending();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18, left: 4),
    child: Row(
      children: [
        Icon(Symbols.more_horiz, size: 20, color: context.palette.textMuted),
        const SizedBox(width: 6),
        Text('${context.assistant.subject} 읽고 있어요', style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = state.dashboard;
    // Without an address the app opens the same first screen on every device.
    if (state.serverUrl.isEmpty) {
      return TextButton.icon(
        key: const ValueKey('enter-hub-address'),
        onPressed: () => state.setup.value = true,
        icon: const Icon(Symbols.dns, size: 18),
        label: const Text('허브 주소 넣고 시작하기'),
      );
    }
    final text = state.error != null || state.chat.chatError != null
        ? '${context.assistant.name} 허브 연결 안 됨'
        : d == null
        ? '${context.assistant.name} 허브 연결 중'
        : '${context.assistant.name} 허브 · ${kstTime(d.generatedAt)} 갱신';
    final line = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: t.bodySmall),
        Icon(Symbols.keyboard_arrow_down, size: 16, color: context.palette.textMuted),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      // Only the alerts end above this line. A conversation scrolls on behind it.
      child: Center(heightFactor: 1, child: state.chat.alerts ? line : _Capsule(child: line)),
    );
  }
}

/// Words that messages scroll behind stand on a surface of their own.
class _Capsule extends StatelessWidget {
  const _Capsule({required this.child, this.padding = progressInsets});
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: padding,
      decoration: ShapeDecoration(color: p.circle, shape: const StadiumBorder(), shadows: p.cardShadow),
      child: child,
    );
  }
}

// The composer. The draft survives fold, rotation and restarts; the round button sends it to
// the assistant's queue and turns into a spinner until the hub answers. A failed send keeps the words.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    this.shellKey,
    required this.compact,
    this.fieldKey,
    required this.onSend,
    this.sendingFlight,
    this.clock,
    required this.fieldHeight,
    this.tray,
  });
  final Widget? tray;
  final double fieldHeight;
  final GlobalKey? fieldKey, shellKey;
  final BubbleFlight? sendingFlight;
  final Animation<double>? clock;
  final VoidCallback onSend;
  final bool compact;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> with WidgetsBindingObserver {
  final _focus = FocusNode();
  final _commands = GlobalKey<CommandBarState>();

  void _queryCommands() => _commands.currentState?.updateQuery(_c.value);

  // Outside edits arrive while building. The list never opens on those or on a moved caret.
  void _caretMoved() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return;
    _commands.currentState?.updateQuery(_c.value, typed: false);
  }

  Future<void> _chooseCommand(ChatCommand command, bool fromChip) async {
    final s = readApp(context);
    if (!s.atHome || s.chat.sending || _importing || DrawerCover.of(context)) return;
    // Changing a setting from the chip must never send or replace an unrelated
    // draft, a quoted reply, or its attachments.
    if (fromChip) {
      try {
        await s.chat.sendSetting(command.command);
        _commands.currentState?.settingSent();
      } catch (_) {
        _notice('설정을 보내지 못했어요.');
      }
      return;
    }
    final old = _c.value;
    final at = slashWord(old.text, old.selection.extentOffset);
    // What is sent at once may only take the place of a draft that is nothing else.
    if (at == null || command.terminal && (!at.alone || s.chat.attachments.isNotEmpty)) return;
    final (text, caret) = command.terminal ? (command.command, command.command.length) : enterCommand(old.text, at, command);
    _c.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
    );
    s.chat.setDraft(_c.plain, linked: _c.text);
    _focus.requestFocus();
    if (command.terminal) {
      _send(hardware: true);
    } else {
      s.chat.commands.used(command);
      setState(() => _submitted = false);
      if (_android && old.isComposingRangeValid && !old.composing.isCollapsed) unawaited(_resetIme(old));
    }
  }

  void _focusChanged() {
    // Whoever turns to the keyboard no longer waits for the microphone.
    if (_focus.hasFocus && _voice.phase == VoicePhase.opening) _voice.close();
    setState(() => _submitted = false);
  }

  late final _voice = VoiceInput(text: _c, write: _hear, submit: _sendHeard, notice: _notice);

  /// The hub and the room that are spoken to.
  (Object, String)? _spokenTo;
  (Object, String) _place(AppState s) => (s.repository, s.chat.roomId);

  void _listen(AppState s) {
    _spokenTo = _place(s);
    unawaited(_voice.start(s.repository as VoiceApi));
  }

  // The last words can come between a change of the room and the next frame.
  void _sendHeard() {
    final s = readApp(context);
    if (_spokenTo == _place(s) && _ready(s)) _send();
  }

  bool get _hasVoice => (isMac || _android) && context.assistant.voice && !readApp(context).call.active && readApp(context).repository is VoiceApi;

  void _voiceChanged() => setState(() {});

  void _hear(TextEditingValue next) {
    if (_spokenTo != _place(readApp(context))) return _voice.close();
    _c.value = next;
    readApp(context).chat.setDraft(_c.plain, linked: _c.text);
    setState(() => _submitted = false);
  }

  // The permission question only takes the focus. It must not end what it was asked for.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached) _voice.stop();
  }

  bool _keyboardUp = false;
  Size? _window;
  int _resize = 0;
  bool _movingIme = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(_focusChanged);
    _voice.addListener(_voiceChanged);
    _c.addListener(_caretMoved);
    _c.addListener(_followCaret);
    if (_android) {
      // ignore: deprecated_member_use
      RawKeyboard.instance.addListener(_readAndroidKeySource);
      _c.addListener(_rememberCaret);
      _focus.addListener(_syncHardwareFocus);
    }
  }

  @override
  void didChangeMetrics() {
    final view = View.of(context);
    final visible = view.viewInsets.bottom > 0;
    // Android can report the old IME inset, then zero, while it moves the
    // keyboard to the new window. Do not disconnect the editor mid-transfer.
    if (_window != view.physicalSize && (_keyboardUp || _movingIme) && _focus.hasPrimaryFocus) {
      final ticket = ++_resize;
      _movingIme = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ticket != _resize) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || ticket != _resize) return;
          _movingIme = false;
          if (_focus.hasPrimaryFocus && View.of(context).viewInsets.bottom == 0) {
            _imeHidden(restore: true);
          }
        });
        WidgetsBinding.instance.scheduleFrame();
      });
    }
    _window = view.physicalSize;
    if (visible) _imeGeneration++;
    if (_keyboardUp && !visible && !_movingIme && _focus.hasFocus) _imeHidden(restore: false);
    _keyboardUp = visible;
  }

  int _imeGeneration = 0;
  Future<void> _imeHidden({required bool restore}) async {
    final generation = ++_imeGeneration;
    if (_android) {
      try {
        if (await composerChannel.invokeMethod<bool>('hasPhysicalKeyboard') == true) return;
      } on MissingPluginException {
        // No native keyboard detector in a widget test.
      } on PlatformException {
        return; // Keep the editor connected if device detection fails.
      }
    }
    if (!mounted || generation != _imeGeneration || _movingIme || !_focus.hasPrimaryFocus || View.of(context).viewInsets.bottom > 0) return;
    if (restore) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } else {
      _focus.unfocus();
    }
  }

  late final _c = LinkedDraft()..skills = _skills;
  final _fieldScroll = ScrollController();
  late final _tagged = Listenable.merge([_c, _fieldScroll]);

  // EditableText scrolls to the caret right after an edit, but the composer
  // then grows over several frames. Keep the caret in view on each of them.
  // Only edits and caret moves start this, never a manual scroll.
  TextEditingValue? _followed;
  bool _chasing = false;

  void _followCaret() {
    final value = _c.value, last = _followed;
    _followed = value;
    if (last != null && last.text == value.text && last.selection.extent == value.selection.extent) return;
    _chasing = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _revealCaret());
  }

  void _chaseCaret({required bool settled}) {
    if (!_chasing) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _revealCaret();
      if (settled) _chasing = false;
    });
  }

  void _revealCaret() {
    final selection = _c.selection;
    if (!mounted || !selection.isValid || !_fieldScroll.hasClients) return;
    final editable = _focus.context?.findAncestorStateOfType<EditableTextState>()?.renderEditable;
    if (editable == null || !editable.attached || !editable.hasSize) return;
    // The rect is relative to the visible part of the field. Like EditableText,
    // reveal the caret's whole line.
    final caret = editable.getLocalRectForCaret(selection.extent);
    final height = caret.height < editable.preferredLineHeight ? editable.preferredLineHeight : caret.height;
    final line = Rect.fromCenter(center: caret.center, width: caret.width, height: height);
    final view = editable.size.height;
    final double by;
    if (line.height >= view) {
      by = line.center.dy - view / 2;
    } else if (line.bottom > view) {
      by = line.bottom - view;
    } else if (line.top < 0) {
      by = line.top;
    } else {
      return;
    }
    final position = _fieldScroll.position;
    final target = (position.pixels + by).clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() > .5) _fieldScroll.jumpTo(target);
  }

  // A keyboard clipboard or the system paste can insert a whole document at once.
  TextEditingValue _holdLongPaste(TextEditingValue old, TextEditingValue next) {
    final text = longInsertion(old, next);
    if (text == null) return next;
    scheduleMicrotask(() {
      if (mounted) _import(text: text);
    });
    return old;
  }

  Set<String> _skills() {
    final s = readApp(context);
    return s.chat.commands.skills.difference(s.assistant.value.hiddenCommands);
  }

  static _ComposerState? _dropTarget;
  ValueNotifier<int>? _compose;
  AppState? _desktopApp;
  void _shortcut(bool attach) {
    if (!mounted || _importing || !_c.value.composing.isCollapsed) return;
    final s = readApp(context);
    if (s.chat.sending || !s.chat.writable) return;
    if (attach) {
      if (s.chat.attachments.length < 10) _import(picker: true);
    } else if (s.atHome && _commands.currentState != null && _c.text.isEmpty && s.chat.attachments.isEmpty) {
      _focus.requestFocus();
      _insert(s, '/');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _queryCommands();
      });
    }
  }

  void _focusComposer() => _focus.requestFocus();

  bool _focusCurrentComposer({bool force = false}) {
    if (!mounted) return false;
    final s = readApp(context);
    if (!s.chat.writable) return false;
    if (!_focus.hasPrimaryFocus) {
      _focus.requestFocus();
    } else if (force) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    }
    return true;
  }

  static int _serial = 0;
  final _dropId = ++_serial;
  bool get _android => defaultTargetPlatform == TargetPlatform.android;
  TextEditingValue? _caret, _dragStart;

  static const _keyboardChannel = OptionalMethodChannel('modori/composer');
  // Some IMEs send an Android key event instead of committing a newline.
  // KeyEvent drops FLAG_SOFT_KEYBOARD and the virtual keyboard device ID.
  // Read just that metadata before Flutter dispatches the matching KeyEvent.
  bool _imeKey = false;
  // ignore: deprecated_member_use
  void _readAndroidKeySource(RawKeyEvent event) {
    final data = event.data;
    // ignore: deprecated_member_use
    _imeKey = data is RawKeyEventDataAndroid && (data.flags & 0x2 != 0 || data.deviceId == -1);
  }

  void _syncHardwareFocus() {
    _keyboardChannel.invokeMethod<void>('editorFocus', _focus.hasPrimaryFocus ? _dropId : -_dropId);
  }

  void _rememberCaret() {
    if (_c.selection.isValid) _caret = _c.value;
  }

  void _setDropTarget(bool active) {
    if (active == (_dropTarget == this)) return;
    _dropTarget = active ? this : null;
    dropChannel.setMethodCallHandler(active ? _receiveDrop : null);
    dropChannel.invokeMethod<void>('target', active ? _dropId : null);
  }

  Future<void> _receiveDrop(MethodCall call) async {
    if (!mounted || call.arguments != _dropId || _dropTarget != this) return;
    if (ModalRoute.isCurrentOf(context) != true || DrawerCover.of(context)) return;
    if (call.method == 'start') {
      _dragStart = _c.selection.isValid ? _c.value : _caret;
    } else if (call.method == 'drop') {
      if (_importing || readApp(context).chat.sending) return _notice('전송이나 첨부가 끝나면 다시 시도해 주세요.');
      await _import(drop: true);
    }
  }

  Future<void> _drop(MethodCall call) async {
    if (!mounted || call.method != 'drop' || ModalRoute.of(context)?.isCurrent != true || DrawerCover.of(context)) return;
    final s = readApp(context);
    final paths = List<String>.from(call.arguments);
    if (s.chat.sending || _importing) return _notice('전송이나 첨부가 끝나면 다시 시도해 주세요.');
    if (paths.length + s.chat.attachments.length > 10) return _notice('첨부는 한 번에 10개까지 가능해요.');
    final files = paths.map((path) => LocalAttachment(XFile(path))).toList();
    final index = _c.insertFiles(files, _c.selection);
    s.chat.setDraft(_c.plain, linked: _c.text);
    s.chat.attach(files, at: index);
    _focus.requestFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _window = View.of(context).physicalSize;
    _keyboardUp = View.of(context).viewInsets.bottom > 0;
    final state = readApp(context);
    // Nobody sees that the microphone is open once something covers the composer.
    if (_voice.phase != VoicePhase.off && (ModalRoute.isCurrentOf(context) == false || DrawerCover.of(context))) scheduleMicrotask(_voice.stop);
    if (_android) {
      _setDropTarget(
        state.tab == AppTab.chat &&
            state.chat.writable &&
            ModalRoute.isCurrentOf(context) == true &&
            !DrawerCover.of(context),
      );
    }
    if (isMac) {
      _desktopApp = state
        ..composerShortcut = _shortcut
        ..focusComposer = _focusCurrentComposer;
    }
    // The Mac menu and a widget's edit button ask for the composer.
    if (_compose != state.compose) {
      _compose?.removeListener(_focusComposer);
      _compose = state.compose..addListener(_focusComposer);
      if (isMac) {
        _dropTarget = this;
        composerChannel.setMethodCallHandler(_drop);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_android) {
      // ignore: deprecated_member_use
      RawKeyboard.instance.removeListener(_readAndroidKeySource);
      if (_focus.hasPrimaryFocus) _keyboardChannel.invokeMethod<void>('editorFocus', -_dropId);
      _setDropTarget(false);
    }
    if (_dropTarget == this) {
      composerChannel.setMethodCallHandler(null);
      _dropTarget = null;
    }
    if (_desktopApp?.composerShortcut == _shortcut) _desktopApp?.composerShortcut = null;
    if (_desktopApp?.focusComposer == _focusCurrentComposer) _desktopApp?.focusComposer = null;
    _compose?.removeListener(_focusComposer);
    _voice.dispose();
    _focus.dispose();
    _c.dispose();
    _fieldScroll.dispose();
    super.dispose();
  }

  bool _submitted = false;
  TextEditingValue? _sentToIme;

  // An Android IME can commit the old composing buffer after the hardware
  // key was handled. Only reject that echo during the input handoff.
  TextEditingValue _filterCommit(TextEditingValue old, TextEditingValue next) {
    final sent = _sentToIme;
    if (sent == null) return next;
    final echo = sent.isComposingRangeValid ? sent.composing.textInside(sent.text) : '';
    final at = old.selection;
    if (next.text.isNotEmpty &&
        (next.text == sent.text || (echo.isNotEmpty && at.isValid && next.text == old.text.replaceRange(at.start, at.end, echo)))) {
      return old;
    }
    _sentToIme = null;
    return next;
  }

  Future<void> _resetIme(TextEditingValue sent) async {
    _sentToIme = sent;
    try {
      await composerChannel.invokeMethod<void>('restartInput');
    } on MissingPluginException {
      // No Android input connection in a widget test.
    } on PlatformException {
      // The activity may be losing focus. The Dart editor is already empty.
    } finally {
      await WidgetsBinding.instance.endOfFrame;
      if (identical(_sentToIme, sent)) _sentToIme = null;
    }
  }

  void _send({bool hardware = false}) {
    _voice.close();
    final sent = _c.value;
    _commands.currentState?.close();
    if (sent.text.startsWith('/model ') || sent.text.startsWith('/thinking ')) _commands.currentState?.settingSent();
    _submitted = true;
    widget.onSend();
    // Reset composing and selection before a second hardware key can arrive.
    final chat = readApp(context).chat;
    if (chat.sending && chat.draft.isEmpty) {
      _c.sync('', const []);
      if (_android && hardware && sent.text.isNotEmpty) unawaited(_resetIme(sent));
    }
  }

  bool _importing = false;

  void _notice(String message) {
    if (mounted) showNotice(context, message);
  }

  void _insert(AppState s, String text) {
    final old = _c.value;
    final range = old.selection.isValid ? old.selection : TextSelection.collapsed(offset: old.text.length);
    final next = old.text.replaceRange(range.start, range.end, text);
    _c.value = _c.formatEditUpdate(
      old,
      TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: range.start + text.length),
      ),
    );
    s.chat.setDraft(_c.plain, linked: _c.text);
    _queryCommands();
    setState(() {});
  }

  Future<void> _dictate() async {
    final s = readApp(context);
    if (isMac) return;
    final room = s.chat.roomId;
    try {
      final words = await composerChannel.invokeMethod<String>('dictate');
      if (mounted && room == s.chat.roomId && words != null && words.isNotEmpty) _insert(s, words);
    } catch (_) {
      _notice('음성 입력을 시작할 수 없어요.');
    }
  }

  Future<void> _import({bool picker = false, bool drop = false, KeyboardInsertedContent? content, String? text}) async {
    if (_importing) {
      if (text != null) _notice('전송이나 첨부가 끝나면 다시 시도해 주세요.');
      return;
    }
    final s = readApp(context);
    final room = s.chat.roomId;
    // Losing window focus during a cross-app drag may invalidate the selection.
    final original = drop && _dragStart?.text == _c.text ? _dragStart! : _c.value;
    setState(() => _importing = true);
    try {
      final remaining = 10 - s.chat.attachments.length;
      List<PlatformFile> files;
      var long = text != null;
      if (picker) {
        files = await chooseAttachments(context, remaining);
      } else if (long) {
        files = [];
      } else {
        try {
          files = await pastedFiles(remaining, content, drop: drop);
        } on MissingPluginException {
          if (content != null || drop) rethrow;
          files = [];
        }
        if (!drop && content == null && files.isEmpty) {
          text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
          if (!mounted || room != s.chat.roomId || text == null || text.isEmpty) return;
          if (text.length <= longPasteLimit) return _insert(s, text);
          long = true;
        }
      }
      // Very long text becomes a file, so the draft stays light and readable.
      if (long) {
        if (s.chat.sending) return _notice('전송이 끝나면 다시 첨부해 주세요.');
        if (s.chat.attachments.length >= 10) return _notice('첨부는 한 번에 10개까지 가능해요.');
        files = [await pastedText(text!, s.chat.attachments)];
      }
      if (!mounted || room != s.chat.roomId || files.isEmpty) return;
      if (s.chat.sending) return _notice('전송이 끝나면 다시 첨부해 주세요.');
      if (files.length + s.chat.attachments.length > 10) return _notice('첨부는 한 번에 10개까지 가능해요.');
      final index = _c.insertFiles(files, original.text == _c.text ? original.selection : _c.selection);
      s.chat.setDraft(_c.plain, linked: _c.text);
      s.chat.attach(files, at: index);
      if (long) _notice('긴 글이라 파일로 붙였어요.');
    } on PlatformException catch (e) {
      _notice(switch (e.code) {
        'count' => '첨부는 한 번에 10개까지 가능해요.',
        'camera_access_denied' || 'camera_access_denied_without_prompt' => '사진을 찍으려면 카메라 권한을 허용해 주세요.',
        _ => '첨부 파일을 읽을 수 없어요. 권한과 파일 크기를 확인해 주세요.',
      });
    } catch (_) {
      _notice('첨부 파일을 읽을 수 없어요.');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Widget _editor(AppState s) {
    final p = context.palette;
    final style = bubbleStyle(context);
    final editor = Actions(
      actions: {PasteTextIntent: CallbackAction<PasteTextIntent>(onInvoke: (_) => _import())},
      child: TextField(
        key: const ValueKey('draft'),
        controller: _c,
        scrollController: _fieldScroll,
        focusNode: _focus,
        onTapOutside: (down) => afterTap(down, () {
          if (mounted && _focus.hasPrimaryFocus) _focus.unfocus();
        }),
        inputFormatters: [
          if (_android) TextInputFormatter.withFunction(_filterCommit),
          TextInputFormatter.withFunction(_holdLongPaste),
          _c,
        ],
        onChanged: (_) {
          _submitted = false;
          _queryCommands();
          final was = s.chat.draft.trim().isNotEmpty;
          s.chat.setDraft(_c.plain, linked: _c.text);
          if (was != s.chat.draft.trim().isNotEmpty) setState(() {});
        },
        contentInsertionConfiguration: ContentInsertionConfiguration(
          allowedMimeTypes: const [
            'image/png',
            'image/jpeg',
            'image/gif',
            'image/webp',
            'image/heic',
            'image/heif',
            'image/avif',
            'image/bmp',
            'application/pdf',
            'video/mp4',
            'audio/mpeg',
            'image/*',
            '*/*',
          ],
          onContentInserted: (content) => _import(content: content),
        ),
        contextMenuBuilder: (context, editor) => AdaptiveTextSelectionToolbar.buttonItems(
          anchors: editor.contextMenuAnchors,
          buttonItems: [
            for (final item in editor.contextMenuButtonItems)
              if (item.type != ContextMenuButtonType.paste) item,
            ContextMenuButtonItem(
              type: ContextMenuButtonType.paste,
              label: '붙여넣기',
              onPressed: () {
                editor.hideToolbar();
                _import();
              },
            ),
          ],
        ),
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        minLines: 1,
        maxLines: 8,
        style: style,
        decoration: InputDecoration(
          hintText: widget.sendingFlight != null
              ? null
              : _voice.phase == VoicePhase.listening
              ? '듣고 있어요…'
              : readApp(context).chat.room?.state != null
              ? '이 작업에 말하기'
              : '${context.assistant.name}에게 메시지 보내기',
          hintMaxLines: 1,
          hintStyle: isMac
              ? style.copyWith(color: p.textMuted)
              : Theme.of(context).textTheme.bodyLarge!.copyWith(fontSize: 17, color: p.textMuted),
          border: InputBorder.none,
          isCollapsed: true,
        ),
      ),
    );
    if (!isMac && !_android) return editor;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        if (event is KeyDownEvent) _sentToIme = null;
        final key = event.logicalKey;
        final enter = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
        if (enter && _imeKey) {
          if (event is KeyDownEvent) _insert(s, '\n');
          return KeyEventResult.handled;
        }
        if (_commands.currentState?.handleKey(event) == true) return KeyEventResult.handled;
        final keys = HardwareKeyboard.instance;
        if (key == LogicalKeyboardKey.escape) {
          _focus.unfocus();
        } else if (key == LogicalKeyboardKey.keyV && (isMac ? keys.isMetaPressed : keys.isControlPressed)) {
          if (event is KeyDownEvent) _import();
        } else if (enter) {
          if (event is KeyRepeatEvent) return KeyEventResult.handled;
          if (keys.isShiftPressed ||
              keys.isControlPressed ||
              (isMac && !s.settings.enterSends ? !keys.isMetaPressed : keys.isMetaPressed)) {
            _insert(s, '\n');
          } else if (isMac && _c.value.isComposingRangeValid && !_c.value.composing.isCollapsed) {
            _c.clearComposing();
          } else if (_ready(s)) {
            _send(hardware: true);
          }
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: editor,
    );
  }

  bool _ready(AppState s) => (s.chat.draft.trim().isNotEmpty || s.chat.attachments.isNotEmpty) && !s.chat.sending && !_importing;

  /// What the microphone does, beside its two buttons.
  Widget _hearing(double height) {
    final words = switch (_voice.phase) {
      VoicePhase.opening => '마이크를 켜고 있어요',
      VoicePhase.finishing => '마저 받아쓰고 있어요…',
      VoicePhase.sending => '마저 듣고 보낼게요…',
      VoicePhase.off || VoicePhase.listening => '듣고 있어요',
    };
    final waits = _voice.phase == VoicePhase.finishing || _voice.phase == VoicePhase.sending;
    return Semantics(
      key: const ValueKey('hearing'),
      container: true,
      liveRegion: true,
      label: words,
      excludeSemantics: true,
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.quick),
        child: waits
            ? Align(
                key: const ValueKey('last-words'),
                alignment: Alignment.centerRight,
                child: Text(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              )
            : Padding(
                key: const ValueKey('wave'),
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: height / 7),
                child: VoiceWave(levels: _voice.levels),
              ),
      ),
    );
  }

  Widget _controls(AppState s, Widget? chip, double chipWidth, double controls, double opened) {
    final speaking = _voice.phase != VoicePhase.off;
    final size = isMac
        ? 30.0
        : widget.compact && !speaking
        ? 36.0
        : 40.0;
    final ready = _ready(s);
    final voice = _hasVoice;
    final empty = s.chat.draft.trim().isEmpty && s.chat.attachments.isEmpty;
    final (role, act) = switch (_voice.phase) {
      VoicePhase.off when voice && empty && !_focus.hasFocus && !s.chat.sending && !_importing => (
        SendRole.listen,
        () => _listen(s),
      ),
      VoicePhase.off => (SendRole.send, ready ? _send : null),
      VoicePhase.listening || VoicePhase.finishing => (SendRole.send, _voice.send),
      VoicePhase.opening || VoicePhase.sending => (SendRole.send, null),
    };
    return Row(
      children: [
        IconButton(
          tooltip: shortcutHint('파일 첨부', 'U'),
          onPressed: s.chat.sending || _importing || s.chat.attachments.length >= 10 ? null : () => _import(picker: true),
          icon: Icon(Symbols.add, size: isMac ? 21 : 26),
        ),
        if (speaking) ...[
          // The empty field still stands here until it has its own line.
          Expanded(
            child: IgnorePointer(
              child: Opacity(opacity: (opened * 2 - 1).clamp(0, 1), child: _hearing(controls)),
            ),
          ),
          IconButton(
            key: const ValueKey('cancel-voice'),
            tooltip: '음성 입력 취소',
            onPressed: _voice.cancel,
            icon: Icon(Symbols.close, size: isMac ? 21 : 26),
          ),
        ] else ...[
          if (chip != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: chipWidth),
              child: chip,
            ),
          const Spacer(),
        ],
        if (_android && !voice && !s.call.active) IconButton(tooltip: '음성 입력', onPressed: _dictate, icon: const Icon(Symbols.mic, size: 24)),
        const SizedBox(width: 6),
        SendButton(
          inkKey: const ValueKey('send'),
          size: size,
          busy: s.chat.sending && widget.sendingFlight == null || speaking && act == null,
          role: role,
          onTap: act,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = readApp(context);
    final p = context.palette;
    _c.sync(s.chat.draft, s.chat.sending ? const [] : s.chat.attachments, linked: s.chat.linkedDraft);
    final speaking = _voice.phase != VoicePhase.off;
    // Nobody may hear on in another room.
    if (speaking && (_spokenTo != _place(s) || s.call.active)) scheduleMicrotask(_voice.close);
    final controls = isMac
        ? 34.0
        : widget.compact && !speaking
        ? 38.0
        : 44.0;
    final duration = Motion.of(context, const Duration(milliseconds: 210));
    final style = bubbleStyle(context);
    final oldHeight = widget.sendingFlight?.composerHeight;
    final corners = BorderRadius.circular(isMac ? 18 : 24);
    final shell = FloatDecoration(
      color: floatFill(context),
      shape: RoundedRectangleBorder(
        borderRadius: corners,
        // Container adds the shape's inward stroke to its own padding.
        // Both states reserve 1 px. The extra focus pixel paints outside.
        side: isMac && _focus.hasFocus
            ? BorderSide(color: p.link, width: 2, strokeAlign: BorderSide.strokeAlignCenter)
            : const BorderSide(color: Colors.transparent),
      ),
      shadows: p.floatShadow,
    );
    Widget body(Widget? chip) => Container(
      key: widget.shellKey,
      padding: EdgeInsets.fromLTRB(6, widget.compact ? 3 : 6, 8, widget.compact ? 3 : 6),
      decoration: oldHeight == null || oldHeight <= controls + (widget.compact ? 8 : 14) || widget.clock == null
          ? shell
          : SendingShell(shell, widget.clock!, oldHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Unfold(
            instant: s.chat.sending || widget.sendingFlight != null,
            child: switch (widget.tray) {
              final tray? => Padding(
                padding: EdgeInsets.only(bottom: widget.compact ? 2 : 0),
                child: tray,
              ),
              null => null,
            },
          ),
          LayoutBuilder(
            builder: (context, box) => ValueListenableBuilder<TextEditingValue>(
              valueListenable: _c,
              child: _editor(s),
              builder: (context, editing, editor) {
                final available = (box.maxWidth - (isMac ? 90 : 155)).clamp(0.0, double.infinity);
                final chipWidth = chip == null ? 0.0 : (available * .52).clamp(0.0, 126.0);
                final left = (isMac ? 42.0 : 48.0) + (chip == null ? 0.0 : chipWidth + 6);
                final right = isMac ? 42.0 : 99.0;
                // Keep drafts above the controls even when the keyboard is dismissed.
                final expanded = speaking || _focus.hasFocus || editing.text.isNotEmpty || widget.tray != null;
                const inset = 12.0;
                final gap = widget.compact ? 0.0 : 6.0;
                var target = controls;
                if (expanded) {
                  final words = editing.text.replaceAll(LinkedDraft.marker, '');
                  final painter = TextPainter(
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 8,
                    text: TextSpan(text: words.length > 4096 ? '' : words, style: style),
                  );
                  var height = (8 * painter.preferredLineHeight).ceilToDouble().clamp(0.0, widget.fieldHeight);
                  if (words.length <= 4096) {
                    painter.layout(maxWidth: (box.maxWidth - 2 * inset).clamp(1.0, double.infinity));
                    height = painter.height.ceilToDouble().clamp(0.0, height);
                  }
                  painter.dispose();
                  target += height + gap * 2;
                }
                // Keep the editor mounted and anchor its controls at the keyboard.
                // On send the flight takes over immediately, with a stable landing.
                final time = editing.text.isEmpty && _submitted ? Duration.zero : duration;
                return TweenAnimationBuilder<Offset>(
                  duration: time,
                  curve: Motion.enter,
                  tween: Tween(end: Offset(expanded ? 1 : 0, target)),
                  child: editor,
                  builder: (context, frame, child) {
                    _chaseCaret(settled: frame == Offset(expanded ? 1 : 0, target));
                    final t = frame.dx;
                    final top = gap * t;
                    final height = frame.dy.clamp(controls, controls + widget.fieldHeight + 2 * gap);
                    return ConstrainedBox(
                      // The names of files in the text can need more lines than its words.
                      constraints: BoxConstraints(minHeight: height, maxHeight: widget.tray == null ? height : double.infinity),
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(left - (left - inset) * t, top, right - (right - inset) * t, (controls + gap) * t),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: (height - top - (controls + gap) * t).clamp(0.0, height),
                              ),
                              child: Align(
                                heightFactor: 1,
                                alignment: Alignment.centerLeft,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(maxHeight: widget.tray == null ? height : widget.fieldHeight),
                                  child: RepaintBoundary(
                                    key: widget.fieldKey,
                                    child: SkillTags(text: editing.text, color: p.text.withValues(alpha: .1), repaint: _tagged, child: child!),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            left: 3 * (1 - t),
                            right: 2 * (1 - t),
                            height: controls,
                            child: _controls(s, chip, chipWidth + (available.clamp(0.0, 126.0) - chipWidth) * t, controls, t),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
    Widget card(Widget? chip) => Stack(
      children: [
        Positioned.fill(child: GlassBackdrop(shape: RoundedRectangleBorder(borderRadius: corners))),
        body(chip),
      ],
    );
    final composer = TapRegion(
      groupId: _focus,
      child: TextFieldTapRegion(
        child: s.atHome && s.repository is CommandApi
            ? CommandBar(
                key: _commands,
                api: s.repository as CommandApi,
                commands: s.chat.commands,
                focus: _focus,
                latest: s.chat.messages.firstOrNull?.seq,
                onSelect: _chooseCommand,
                builder: card,
              )
            : card(null),
      ),
    );
    // A swipe down closes the keyboard unless it scrolls a long draft back up.
    return KeyboardSwipeDismiss(
      armed: () => !_fieldScroll.hasClients || _fieldScroll.offset <= 0,
      child: composer,
    );
  }
}

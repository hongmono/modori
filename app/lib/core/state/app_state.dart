import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/haptics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/alert_socket.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/overview_controller.dart';
import 'package:modori/features/call/presentation/call_controller.dart';
import 'package:modori/features/chat/presentation/chat_controller.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';
import 'package:modori/features/navigation/presentation/navigation_controller.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/features/settings/presentation/app_settings.dart';
import 'package:modori/features/settings/presentation/home_widgets.dart';
import 'package:modori/features/settings/presentation/server_update.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';
import 'package:modori/features/spaces/presentation/space_sync.dart';
import 'package:modori/features/tasks/presentation/task_controller.dart';
import 'package:modori/features/today/presentation/today_controller.dart';
import 'package:modori/core/runtime.dart';

export 'package:modori/features/navigation/presentation/navigation_controller.dart' show AppTab;
export 'package:modori/features/tasks/presentation/task_controller.dart' show TaskScope;

final foregroundProvider = NotifierProvider<ForegroundController, bool>(ForegroundController.new);

class ForegroundController extends Notifier<bool> {
  @override
  bool build() => true;
  void setActive(bool active) => state = active;
}

final appProvider = Provider<AppState>((ref) => throw StateError('App not initialized'));

AppState readApp(BuildContext context) => ProviderScope.containerOf(context, listen: false).read(appProvider);

/// Owns one provider container per app window and coordinates platform lifecycle.
class AppState {
  AppState({
    required PreferencesStore prefs,
    required HubRepository Function(String url) connect,
    DateTime Function()? now,
    this.installer,
    bool desktop = false,
  }) : _prefs = prefs,
       _connect = connect,
       now = now ?? DateTime.now {
    final saved = prefs.getString(_kServer);
    final url = saved ?? initialServer;
    // Phones and computers open the same first screen while no hub is set. A new
    // computer asks even when the build names a hub.
    setup.value =
        url.isEmpty ||
        desktop &&
            (saved == null || saved.isEmpty) &&
            (prefs.containsKey('desktopMode') || (!prefs.containsKey('draft') && !prefs.containsKey('notifications')));
    serverUrl = setup.value ? '' : url;

    repository = connect(serverUrl);
    container = ProviderContainer(overrides: [appProvider.overrideWithValue(this)]);
    character.active.addListener(_syncAlertAvatar);
  }

  static const defaultServer = defaultHubUrl;
  static const initialServer = String.fromEnvironment('MODORI_DEFAULT_SERVER', defaultValue: defaultServer);
  static const _kServer = 'serverUrl';

  late final ProviderContainer container;
  ChatController get chat => container.read(chatProvider.notifier);
  SpaceController get boards => container.read(spaceProvider.notifier);
  TaskController get work => container.read(taskProvider.notifier);
  WorkState get workState => container.read(taskProvider);
  bool get active => container.read(foregroundProvider);
  SettingsController get settings => container.read(settingsProvider.notifier);
  PetController get pet => container.read(petProvider.notifier);
  UpdateController get updates => container.read(updateProvider.notifier);
  PreferencesStore get prefs => _prefs;
  final PreferencesStore _prefs;
  final HubRepository Function(String url) _connect;
  final DateTime Function() now;
  late HubRepository repository;
  final character = CharacterSession();
  late final call = CallController(this);
  final assistant = ValueNotifier(Assistant.installation);
  Future<void>? _identity;
  int _identityGeneration = 0;

  final setup = ValueNotifier(false);
  Future<void> connectServer(String url) async {
    final check = _connect(url);
    try {
      if (!await check.health()) throw StateError('unavailable');
      if (check is HttpHubRepository) await check.directory();
    } finally {
      if (check is HttpHubRepository) check.close();
    }
    final first = setup.value;
    await setServer(url);
    if (_disposed) return;
    setup.value = false;
    if (first && (Platform.isMacOS || Platform.isAndroid) && repository is HttpHubRepository && _socket == null) await initNotifications();
  }

  Future<void> refreshChannels() async {
    final api = repository;
    if (api is! OwnerManagement) return;
    await _identity;
    if (!_disposed && api == repository) await _loadIdentity(api as OwnerManagement);
  }

  Future<void> toggleExtension(String id, bool enabled) => _changeExtension((api) => api.setExtension(id, enabled));
  Future<void> deleteExtension(String id, bool deleted) => _changeExtension((api) => api.deleteExtension(id, deleted));

  Future<void> _changeExtension(Future<void> Function(OwnerManagement api) change) async {
    final api = repository as OwnerManagement;
    await change(api);
    await _identity;
    if (_disposed || !identical(api, repository)) return;
    await _loadIdentity(api, strict: true);
    await boards.syncSpaces();
    if (!_disposed && identical(api, repository)) await chat.syncChat();
  }

  Future<void> _loadIdentity(OwnerManagement api, {bool strict = false}) async {
    final generation = ++_identityGeneration;
    try {
      final profile = await api.assistant();
      if (_disposed || generation != _identityGeneration || !identical(api, repository)) return;
      assistant.value = profile;
      CallController.offerPhone(profile.phone);
      unawaited(container.read(settingsSyncProvider).check(profile.settings));
      if (Platform.isAndroid || Platform.isMacOS || Platform.isIOS) {
        unawaited(_alerts.invokeMethod<void>('profile', {'name': profile.name}).catchError((Object _) {}));
      }
      if ((tab == AppTab.tasks && !profile.tasks) ||
          !profile.hasChannel(chat.room?.forum ?? chat.roomId)) {
        goHome();
      }
    } catch (_) {
      if (strict) rethrow;
      // A failed discovery must not erase the installed identity.
    } finally {
      if (identical(api, repository)) _identity = null;
    }
  }

  /// Null when no platform installer is registered.
  final AppInstaller? installer;

  late String serverUrl;

  AppTab get tab => container.read(tabProvider);
  OverviewController get overview => container.read(overviewProvider.notifier);
  Dashboard? get dashboard => container.read(overviewProvider).dashboard;
  List<AssistantRequest>? get requests => container.read(overviewProvider).requests;
  String? get error => container.read(overviewProvider).error;

  // macOS can display an unfocused window. Receiving messages is independent
  // of the foreground flag used by read receipts and notification dismissal.
  bool get _receiveChat => active || defaultTargetPlatform == TargetPlatform.macOS;

  void setActive(bool active) {
    if (_disposed || this.active == active) return;
    container.read(foregroundProvider.notifier).setActive(active);
    if (setup.value) return;
    call.foreground();
    character.foreground(active);
    if (!_receiveChat) {
      _stopEvents();
      _socket?.close();
    } else if (active) {
      screenRevision.value++;
      _listen();
      if (!Platform.isMacOS) _socket?.connect(serverUrl);
    }
    work.syncSessions();
    boards.pauseSpaces(!active);
  }

  final screenRevision = ValueNotifier(0);
  bool _disposed = false;

  bool get inHomeChannel => chat.roomId == 'chat';
  bool get atHome => inHomeChannel && tab == AppTab.chat;
  void goHome() {
    if (atHome) return;
    selectTab(AppTab.chat);
  }

  void showConversation() {
    container.read(tabProvider.notifier).select(AppTab.chat);
    work.syncSessions();
  }

  void selectTab(AppTab t) {
    // Tasks sit over the assistant channel. Switching is not a room-open
    // event: keep the current chat viewport even when unread messages arrive.
    if (!inHomeChannel) {
      chat.openRoom('chat', conversation: true);
      if (t == AppTab.chat) return;
    }
    if (tab == AppTab.tasks && t != AppTab.tasks) work.selectTask(null);
    if (t == AppTab.tasks && !assistant.value.tasks) return;
    if (t == AppTab.tasks) {
      work.selectTask(null);
      unawaited(work.syncTasks());
    }
    container.read(tabProvider.notifier).select(t);
    work.syncSessions();
    chat.markRead();
  }

  static const _alerts = MethodChannel('modori/alerts');

  AlertSocket? _socket;
  StreamSubscription<ScreenChange>? _events;
  StreamSubscription<Map<String, dynamic>>? _writing;

  void _stopEvents() {
    _events?.cancel();
    _events = null;
    _writing?.cancel();
    _writing = null;
    if (!_disposed) chat.writing(const {});
  }

  void _listen() {
    final api = repository;
    if (_disposed || _events != null || api is! ScreenEvents || !_receiveChat) return;

    _writing?.cancel();
    _writing = api is WritingEvents ? (api as WritingEvents).writing.listen(chat.writing) : null;
    _events = (api as ScreenEvents).screenChanges().listen(
      (event) {
        if (_disposed || !_receiveChat || api != repository) return;

        if (!active && event != ScreenChange.chat) {
          if (Platform.isMacOS && event == ScreenChange.spaces) {
            character.refresh(background: true);
            // The window can be in sight while a setting is changed from the phone.
            unawaited(refreshChannels());
          }
          return;
        }
        switch (event) {
          case ScreenChange.chat:
            unawaited(chat.syncChat(chatOnly: true));
          case ScreenChange.spaces:
            character.refresh();
            screenRevision.value++;
            unawaited(homeWidgets.invokeMethod<void>('changed'));
            unawaited(
              refreshChannels().then((_) {
                if (!_disposed) return boards.syncSpaces();
              }),
            );
          case ScreenChange.tasks:
            if (!assistant.value.tasks) return;
            unawaited(work.syncTasks());
            unawaited(overview.readCounts(api));
            unawaited(work.syncSessions(quiet: true));
            unawaited(work.refreshSelection());
          case ScreenChange.sessions:
            unawaited(work.syncSessions(quiet: true));
            if (assistant.value.tasks) unawaited(overview.readCounts(api));
          case ScreenChange.requests:
            unawaited(overview.readAnswers(api));
        }
      },
      onError: (Object _) {},
      onDone: () {
        if (_disposed || !_receiveChat || api != repository) return;
        _events = null;
      },
    );
  }

  void _onBatch() {
    if (_disposed || !_receiveChat) return;
    // Delivery batches also wake on read changes and after a hub reconnect.
    unawaited(chat.syncChat(chatOnly: true));
    if (!active) return;
    if (work.listed) unawaited(work.syncSessions(quiet: true));
    if (requests?.any((r) => r.source == 'app' && r.state == RequestState.queued) == true) unawaited(overview.readAnswers(repository));
  }

  VoidCallback? revealRoom;
  bool Function({bool force})? focusComposer;
  ValueChanged<bool>? composerShortcut, jumpChat;

  /// Scrolls the open conversation to a message that is already loaded.
  ValueChanged<int>? revealMessage;
  final compose = ValueNotifier<int>(0);

  void _syncAlertAvatar() {
    if (_disposed || !Platform.isMacOS) return;
    final rig = character.active.value;
    unawaited(_alerts.invokeMethod<void>('avatar', {'id': rig?.id, 'bytes': rig?.portrait.bytes}).catchError((Object _) {}));
  }

  Future<void> initNotifications() async {
    _alerts.setMethodCallHandler((call) async {
      if (call.method == 'foregroundMessage') {
        // In the open room the reply itself is felt, see [ChatController.syncChat].
        if (call.arguments != chat.roomId) Haptics.play(Touch.send, Impact.light);
        await chat.syncChat();
      }
      if (call.method == 'openRoom') {
        revealRoom?.call();
        final String room = call.arguments;
        // A notification can outlive its channel, or reach a device before the switch does.
        final channel = chat.rooms.where((r) => r.id == room).firstOrNull?.forum ?? room;
        if (assistant.value.hiddenSpaces.contains(channel) || room == 'alerts' && !assistant.value.alerts) return goHome();
        chat.openRoom(room, conversation: true);
      }
    });
    if ((Platform.isMacOS || Platform.isAndroid) && repository is HttpHubRepository) {
      _socket ??= AlertSocket(mac: Platform.isMacOS, onBatch: _onBatch);
    }
    _syncAlertAvatar();
    final start = await _alerts.invokeMethod<String>('initialRoom');
    if (_disposed) return;
    if (start != null) chat.openRoom(start, conversation: true);
    if (active || Platform.isMacOS) _socket?.connect(serverUrl);
    await settings.setNotifications(_prefs.getBool('notifications') ?? true);
  }

  Future<void> setServer(String url) async {
    call.hangUp();
    _socket?.close();
    _stopEvents();
    overview.reset();
    chat.reset();
    work.reset();
    boards.resetSpaces();
    _identity = null;
    character.reset();
    assistant.value = Assistant.installation;
    CallController.offerPhone(false);
    serverUrl = url.trim();
    if (repository case final HttpHubRepository previous) previous.close();
    final api = repository = _connect(serverUrl);
    await _prefs.setString(_kServer, serverUrl);
    if (_disposed || api != repository) return;
    updates.reset();
    container.invalidate(serverUpdateProvider);
    container.invalidate(todayProvider);
    if (serverUrl.isEmpty) return;
    work.syncSessions();
    if (active || Platform.isMacOS) _socket?.connect(serverUrl);
    // iOS also passes the new hub to its home-screen widgets this way.
    if (_socket != null || settings.notifications || Platform.isIOS) await settings.setNotifications(settings.notifications);
    if (Platform.isMacOS) unawaited(updates.checkUpdate());
    await refresh();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    character.active.removeListener(_syncAlertAvatar);
    if (_socket != null) _alerts.setMethodCallHandler(null);
    _socket?.close();
    _stopEvents();
    call.dispose();
    setup.dispose();
    screenRevision.dispose();
    character.dispose();
    assistant.dispose();
    compose.dispose();

    boards.pauseSpaces(true);

    container.dispose();
    if (repository case final HttpHubRepository api) api.close();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    if (serverUrl.isEmpty) return overview.refresh();
    _listen();
    if (repository is ServerUpdates) container.read(serverUpdateProvider.notifier).check();
    character.connect(repository, serverUrl);
    if (repository case final HttpHubRepository api) {
      _identity ??= _loadIdentity(api);
    }
    // Other programs may be slow to answer. Nothing else waits for them.
    if (assistant.value.tasks) unawaited(work.syncSessions(quiet: true));
    await Future.wait([
      chat.syncChat(force: true),
      if (assistant.value.tasks) work.syncTasks(),
      overview.refresh(),
      work.refreshSelection(),
    ]);
  }
}

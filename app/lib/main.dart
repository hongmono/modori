import 'package:modori/features/chat/presentation/character.dart';

import 'dart:io';

import 'package:modori/features/settings/presentation/connect_hub.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/assistant.dart';
import 'package:modori/core/free_memory.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/tap_feedback.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/quiet.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/navigation/presentation/shell.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';
import 'package:modori/core/runtime.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeCore();
  // Android 15 and later always draw behind the system bars. Older ones have to be asked.
  if (Platform.isAndroid) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final state = AppState(
    desktop: isDesktop,
    prefs: await PreferencesStore.load(),
    connect: (url) => HttpHubRepository(url, mac: Platform.isMacOS),
    installer: (Platform.isAndroid || Platform.isMacOS) ? ChannelInstaller() : null,
  );
  runApp(ModoriApp(state: state));
  WidgetsBinding.instance.addPostFrameCallback((_) => CharacterRuntime.load().whenComplete(state.pet.start));
  if (state.setup.value) return;
  state.refresh();
  state.updates.checkUpdate();
  if (Platform.isAndroid || Platform.isMacOS || Platform.isIOS) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      state.initNotifications();
    });
  }
}

class ModoriApp extends StatefulWidget {
  const ModoriApp({super.key, required this.state});
  final AppState state;

  @override
  State<ModoriApp> createState() => _ModoriAppState();
}

class _ModoriAppState extends State<ModoriApp> with WidgetsBindingObserver {
  // Reuse theme instances so a chat refresh cannot start a theme transition.
  final _themes = <(Brightness, Color?), ThemeData>{};
  ThemeData _theme(Brightness brightness, Color? color) =>
      _themes.putIfAbsent((brightness, color), () => buildTheme(brightness, accent: color));

  bool? _keyWindow;
  bool _resumed = true;
  bool _hidden = false, _minimized = false, _resting = false;

  void _trim() {
    imageCache.clear();
    imageCache.clearLiveImages();
  }

  @override
  void didHaveMemoryPressure() {
    _trim();
    widget.state.boards.dropLooks();
  }

  void _updateVisibility() {
    final resting = _hidden || _minimized;
    if (_resting == resting) return;
    setState(() => _resting = resting);
    CharacterRuntime.rest(resting);
    if (resting) {
      _trim();
      // In hidden/paused Flutter stops requesting ordinary frames. Flush
      // disposal even when no animation will request the next frame.
      _flush(_bufferLife);
    }
  }

  bool _key(KeyEvent event) {
    Quiet.wake();
    return false;
  }

  // Pictures that were scrolled away come from the disk again when they are needed.
  void _quiet() {
    if (Quiet.value.value) imageCache.clear();
  }

  void _pointer(PointerEvent event) => Quiet.wake();

  // The renderer keeps an unused buffer for four more frames.
  static const _bufferLife = 6;

  void _flush(int frames) {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!mounted || !_resting) return;
      _trim();
      frames > 1 ? _flush(frames - 1) : releaseUnusedMemory();
    });
    binding.scheduleForcedFrame();
  }

  void _updateActivity() {
    final active = !_resting && _resumed && _keyWindow != false;
    if (active == widget.state.active) return;
    widget.state.setActive(active);
    if (active && !widget.state.setup.value) widget.state.refresh();
  }

  @override
  void initState() {
    super.initState();
    Quiet.value.addListener(_quiet);
    HardwareKeyboard.instance.addHandler(_key);
    Quiet.wake();
    imageCache
      ..maximumSizeBytes = 16 << 20
      ..maximumSize = 64;
    WidgetsBinding.instance.addObserver(this);
    releaseUnusedMemory(const Duration(seconds: 4));
    watchTransparency();
    if (isMac) {
      // A window launched behind another app can have no lifecycle event
      // until first activation. Never acknowledge its messages in the meantime.
      MacTitleRow.channel.setMethodCallHandler((call) async {
        if (call.method == 'minimized' && mounted) {
          _minimized = call.arguments == true;
          _updateVisibility();
          _updateActivity();
        }
        if (call.method == 'keyChanged' && mounted) {
          _keyWindow = call.arguments == true;
          _updateActivity();
        }
        if (call.method == 'fullScreen' && mounted) {
          MacWindow.fullScreen.value = call.arguments == true;
        }
      });
      MacTitleRow.channel.invokeMethod<bool>('isKey').then((value) {
        if (!mounted || value == null || _keyWindow != null) return;
        _keyWindow = value;
        _updateActivity();
      });
    }
  }

  @override
  void dispose() {
    if (isMac) {
      MacTitleRow.channel.setMethodCallHandler(null);
      MacWindow.fullScreen.value = false;
    }
    Quiet.value.removeListener(_quiet);
    HardwareKeyboard.instance.removeHandler(_key);
    Quiet.stop();
    widget.state.character.detach();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _hidden = s == AppLifecycleState.hidden || s == AppLifecycleState.paused || s == AppLifecycleState.detached;
    _updateVisibility();
    _resumed = s == AppLifecycleState.resumed;
    if (_resumed) CharacterRuntime.refreshPower();
    _updateActivity();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: widget.state.container,
    child: ValueListenableBuilder<Assistant>(
      valueListenable: widget.state.assistant,
      builder: (_, assistant, _) => AssistantScope(
        assistant: assistant,
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            title: productName(View.of(context).platformDispatcher.locale),
            locale: const Locale('ko'),
            supportedLocales: const [Locale('ko')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            scrollBehavior: isMac ? const MacScrollBehavior() : null,
            debugShowCheckedModeBanner: false,
            theme: _theme(Brightness.light, ref.watch(settingsProvider.select((p) => p.accent)) ?? assistant.color),
            darkTheme: _theme(Brightness.dark, ref.watch(settingsProvider.select((p) => p.accent)) ?? assistant.color),
            themeMode: ref.watch(settingsProvider.select((s) => s.themeMode)),
            builder: (context, child) => SurfaceSettings(
              resting: _resting,
              child: Consumer(
              builder: (context, ref, wrapped) {
                final scale = ref.watch(settingsProvider.select((p) => p.fontPercent)) / 100;
                if (scale == 1) return wrapped!;
                final media = MediaQuery.of(context);
                return MediaQuery(
                  data: media.copyWith(textScaler: TextScaler.linear(media.textScaler.scale(16) / 16 * scale)),
                  child: wrapped!,
                );
              },
              child: TickerMode(
                enabled: !_resting,
                child: Listener(
                  onPointerDown: _pointer,
                  onPointerMove: _pointer,
                  onPointerHover: _pointer,
                  onPointerSignal: _pointer,
                  onPointerPanZoomUpdate: _pointer,
                  child: TapFeedback(child: child!),
                ),
              ),
              ),
            ),
            home: ValueListenableBuilder(
              valueListenable: widget.state.setup,
              builder: (_, setup, _) => setup ? const ConnectHub() : const AppShell(),
            ),
          ),
        ),
      ),
    ),
  );
}

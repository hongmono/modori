import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/features/settings/data/updater.dart';

@immutable
class Preferences {
  const Preferences({
    required this.themeMode,
    required this.sidebarOpen,
    required this.profilePanel,
    required this.tasksPanel,
    required this.notifications,
    required this.preview,
    required this.fontPercent,
    required this.sendMotion,
    this.characterMotion,
    required this.enterSends,
    this.accent,
  });
  final ThemeMode themeMode;
  final bool sidebarOpen, profilePanel, tasksPanel, notifications, preview, sendMotion, enterSends;
  final int fontPercent;
  final bool? characterMotion;
  final Color? accent;
  Preferences change({
    ThemeMode? themeMode,
    bool? sidebarOpen,
    bool? profilePanel,
    bool? tasksPanel,
    bool? notifications,
    bool? preview,
    int? fontPercent,
    bool? sendMotion,
    bool? characterMotion,
    bool? enterSends,
    int? accent,
  }) => Preferences(
    themeMode: themeMode ?? this.themeMode,
    sidebarOpen: sidebarOpen ?? this.sidebarOpen,
    profilePanel: profilePanel ?? this.profilePanel,
    tasksPanel: tasksPanel ?? this.tasksPanel,
    notifications: notifications ?? this.notifications,
    preview: preview ?? this.preview,
    fontPercent: fontPercent ?? this.fontPercent,
    sendMotion: sendMotion ?? this.sendMotion,
    characterMotion: characterMotion ?? this.characterMotion,
    enterSends: enterSends ?? this.enterSends,
    accent: accent == null
        ? this.accent
        : accent == 0
        ? null
        : Color(accent),
  );
}

final settingsProvider = NotifierProvider<SettingsController, Preferences>(SettingsController.new);
final updateProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);

class SettingsController extends Notifier<Preferences> {
  late final app = ref.read(appProvider);
  @override
  Preferences build() {
    final prefs = app.prefs;
    final accent = prefs.getInt('accent') ?? 0;
    return Preferences(
      fontPercent: prefs.getInt('fontPercent') ?? 100,
      accent: accent == 0 ? null : Color(accent),
      sendMotion: prefs.getBool('sendMotion') ?? true,
      characterMotion: prefs.getBool('characterMotion'),
      enterSends: prefs.getBool('enterSends') ?? true,
      themeMode: ThemeMode.values.byName(prefs.getString('themeMode') ?? ThemeMode.system.name),
      sidebarOpen: prefs.getBool('sidebarOpen') ?? true,
      profilePanel: prefs.getBool('profilePanel') ?? true,
      // The Mac starts with the assistant's panel, which has the same place.
      tasksPanel: prefs.getBool('tasksPanel') ?? !isMac,
      notifications: false,
      preview: prefs.getBool('preview') ?? true,
    );
  }

  ThemeMode get themeMode => state.themeMode;
  bool get sidebarOpen => state.sidebarOpen;
  bool get profilePanel => state.profilePanel;

  /// The handed-over work beside the conversation, where there is room for it.
  bool get tasksPanel => state.tasksPanel;
  bool get notifications => state.notifications;
  bool get preview => state.preview;
  bool get sendMotion => state.sendMotion;
  bool get enterSends => state.enterSends;
  void setFont(int percent) {
    state = state.change(fontPercent: percent);
    app.prefs.setInt('fontPercent', percent);
  }

  void setAccent(int color) {
    state = state.change(accent: color);
    app.prefs.setInt('accent', color);
  }

  void setCharacterMotion(bool enabled) {
    state = state.change(characterMotion: enabled);
    app.prefs.setBool('characterMotion', enabled);
  }

  void setMotion(bool value) {
    state = state.change(sendMotion: value);
    app.prefs.setBool('sendMotion', value);
  }

  void setEnter(bool value) {
    state = state.change(enterSends: value);
    app.prefs.setBool('enterSends', value);
  }

  void toggleSidebar() {
    state = state.change(sidebarOpen: !sidebarOpen);
    app.prefs.setBool('sidebarOpen', sidebarOpen);
  }

  /// The Mac's panel under the assistant's face. In a window without the room
  /// for it the work has a panel of its own; either one is the Mac's one panel.
  void showProfilePanel(bool open) {
    state = state.change(profilePanel: open, tasksPanel: isMac ? false : null);
    app.prefs.setBool('profilePanel', profilePanel);
    app.prefs.setBool('tasksPanel', tasksPanel);
  }

  void showTasksPanel(bool open) {
    state = state.change(tasksPanel: open, profilePanel: open && isMac ? false : null);
    app.prefs.setBool('tasksPanel', tasksPanel);
    app.prefs.setBool('profilePanel', profilePanel);
  }

  void setThemeMode(ThemeMode mode) {
    state = state.change(themeMode: mode);
    app.prefs.setString('themeMode', mode.name);
  }

  Future<void> setPreview(bool value) async {
    await const MethodChannel('modori/alerts').invokeMethod<void>('preview', {'show': value});
    if (!ref.mounted) return;
    state = state.change(preview: value);
    await app.prefs.setBool('preview', value);
  }

  Future<void> setNotifications(bool enabled) async {
    final base = app.serverUrl;
    var allowed = false;
    try {
      allowed =
          await const MethodChannel('modori/alerts')
              .invokeMethod<bool>('configure', {
                'base': base,
                'enable': enabled,
                'preview': preview,
                // Android reads its relay from resources. iOS asks only when a relay can wake it.
                'relay': pushRelay,
              }) ??
          false;
    } on MissingPluginException {
      allowed = false;
    } on PlatformException {
      allowed = false;
    }
    if (!ref.mounted || base != app.serverUrl) return;
    state = state.change(notifications: allowed);
    await app.prefs.setBool('notifications', allowed);
  }
}

class UpdateController extends Notifier<UpdateState> {
  late final app = ref.read(appProvider);
  @override
  UpdateState build() => const UpdateUnknown();
  UpdateState get update => state;
  void reset() => state = const UpdateUnknown();
  Future<void> checkUpdate() async {
    final api = app.repository;
    final i = app.installer;
    if (i == null || state is UpdateDownloading || state is UpdateChecking) return;
    if (ref.mounted && api == app.repository) state = const UpdateChecking();

    try {
      final latest = await api.latestRelease();
      final mine = await i.versionCode();
      if (ref.mounted && api == app.repository) {
        state = latest != null && latest.versionCode > mine ? UpdateAvailable(latest) : const UpToDate();
      }
    } catch (e) {
      if (ref.mounted && api == app.repository) state = UpdateFailed(e.toString());
    }
  }

  /// Reads the newest release again first: the app may have been open since an
  /// older one, or a try with what it knew may have failed.
  Future<void> downloadUpdate() async {
    final api = app.repository;
    final i = app.installer;
    final s = state;
    final known = switch (s) {
      UpdateAvailable(:final release) => release,
      UpdateFailed(:final release?) => release,
      _ => null,
    };
    if (i == null || known == null) return;
    if (ref.mounted && api == app.repository) state = UpdateDownloading(known, 0);

    var release = known;
    try {
      final latest = await api.latestRelease();
      final mine = await i.versionCode();
      if (!ref.mounted || api != app.repository) return;
      if (latest == null || latest.versionCode <= mine) {
        state = const UpToDate();
        return;
      }
      state = UpdateDownloading(release = latest, 0);
    } catch (_) {
      // The release known so far keeps its own address.
      if (!ref.mounted || api != app.repository) return;
    }
    try {
      final file = await fetchVerified(api, release, await i.cacheDir(), (p) {
        if (ref.mounted && api == app.repository) state = UpdateDownloading(release, p.clamp(0, 1));
      });
      if (ref.mounted && api == app.repository) state = UpdateReady(release, file.path);
    } catch (e) {
      if (ref.mounted && api == app.repository) state = UpdateFailed(e is FormatException ? e.message : e.toString(), release);
    }
  }

  /// Opens Android's install screen. Returns false when Android first asks to allow installs from this app.
  Future<bool> installUpdate() async {
    final s = state;
    final api = app.repository;
    final installer = app.installer;
    if (s is! UpdateReady || installer == null) return false;
    try {
      return await installer.install(s.path);
    } on PlatformException catch (e) {
      if (!Platform.isMacOS) rethrow;
      if (ref.mounted && api == app.repository) state = UpdateFailed(e.message ?? '설치할 수 없어요.', s.release);

      return false;
    }
  }
}

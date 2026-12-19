import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'package:modori/core/generated/api.dart' show ArtFonts, drawArt;
import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/conversations.dart';

/// Home-screen widgets as the hub sends them to a phone: values already filled in.
abstract interface class WidgetsApi {
  /// `{at, refreshing, widgets:[{id,title,root,components,style,art,open,stale}]}`.
  Future<Json> widgets();

  /// The SVG of one picture layer. The key changes whenever its values change.
  Future<String> widgetArt(String id, String key);

  /// Sends one of the widget's declared actions, the same command a home-screen tap sends.
  Future<void> widgetAction(String id, String action);
}

mixin WidgetsRemote implements WidgetsApi {
  HubClient get client;

  @override
  Future<Json> widgets() async => await client.decode(client.core.widgets()) as Json;
  @override
  Future<String> widgetArt(String id, String key) => client.call(client.core.widgetArt(id: id, key: key));
  @override
  Future<void> widgetAction(String id, String action) => client.call(client.core.widgetAction(id: id, action: action));
}

/// One copy of the feed per hub, shared by every widget shown in the conversation.
class WidgetFeed {
  WidgetFeed._(this.api);
  static final _feeds = Expando<WidgetFeed>();
  static WidgetFeed of(WidgetsApi api) => _feeds[api] ??= WidgetFeed._(api);

  final WidgetsApi api;

  /// Changes after every answer, also a failed one.
  final changes = ValueNotifier(0);
  Map<String, Json>? _widgets;
  bool offline = false;
  DateTime? fetched;
  Future<void>? _loading;
  bool _again = false;

  bool get loaded => _widgets != null;
  Json? widget(String id) => _widgets?[id];

  /// A change during a request asks once more, so the last change is never missed.
  Future<void> refresh() {
    if (_loading case final running?) {
      _again = true;
      return running;
    }
    return _loading = _load();
  }

  Future<void> _load() async {
    try {
      do {
        _again = false;
        final feed = await api.widgets();
        _widgets = {
          for (final w in (feed['widgets'] as List? ?? const []).whereType<Map>()) '${w['id']}': w.cast<String, dynamic>(),
        };
        offline = false;
        fetched = DateTime.now();
      } while (_again);
    } catch (_) {
      offline = true;
    } finally {
      _loading = null;
      changes.value++;
    }
  }

  final _svgs = <String, Future<String>>{};
  Future<String> svg(String id, String key) => _svgs[key] ??= api.widgetArt(id, key).catchError((Object e) {
    _svgs.remove(key);
    throw e;
  });

  final _pictures = <String, Future<Uint8List>>{};

  /// The picture drawn at this size, theme and pixel density.
  Future<Uint8List> picture(String id, String key, {required double width, required double height, required double scale, required bool dark}) {
    final name = '$key $width $height $scale $dark';
    final saved = _pictures.remove(name);
    if (saved != null) return _pictures[name] = saved;
    if (_pictures.length >= 16) _pictures.remove(_pictures.keys.first);
    final drawn = svg(id, key).then((svg) => drawWidgetArt(fillArtColors(svg, dark), width, height, scale));
    _pictures[name] = drawn;
    return drawn.catchError((Object e) {
      _pictures.remove(name);
      throw e;
    });
  }
}

/// The colors a phone fills in for `{{surface}}`, `{{text}}`, `{{muted}}`, `{{accent}}` and `{{line}}`.
const widgetArtColors = {
  false: {'surface': '#FCFAF7', 'text': '#141414', 'muted': '#6B6862', 'accent': '#D97757', 'line': '#E5E2DC'},
  true: {'surface': '#151515', 'text': '#F0EFEC', 'muted': '#96958D', 'accent': '#D97757', 'line': '#292929'},
};

String fillArtColors(String svg, bool dark) {
  var out = svg;
  widgetArtColors[dark]!.forEach((name, color) => out = out.replaceAll('{{$name}}', color));
  return out;
}

Future<ArtFonts>? _fonts, _noFonts;

/// The app's own font, so text in a picture looks the same on every platform.
Future<ArtFonts> _loadFonts() async {
  final files = <Uint8List>[];
  for (final weight in const ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final data = await rootBundle.load('assets/fonts/Pretendard-$weight.otf');
    files.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }
  return ArtFonts.load(files: files);
}

/// Draws with the same Rust renderer as the Android home screen and returns PNG bytes.
Future<Uint8List> drawWidgetArt(String svg, double width, double height, double scale) async {
  final text = svg.contains('<text');
  final fonts = await (text ? _fonts ??= _loadFonts() : _noFonts ??= ArtFonts.load(files: const []));
  return drawArt(svg: svg, fonts: fonts, width: width, height: height, scale: scale);
}

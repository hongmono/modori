import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:modori/core/ui/visible_surface.dart';
import 'package:flutter/services.dart';

import 'package:modori/core/network/attachments.dart';
import 'package:modori/core/ui/external_link.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart';
import 'package:modori/features/chat/presentation/attachment_motion.dart';

const _maxHtml = 1024 * 1024;

// Never run a partial document. Plain text snippets may end mid-codepoint.
Future<String> fileText(Uri url, {bool excerpt = false}) async {
  try {
    final bytes = await readAttachment(url, excerpt: excerpt, limit: excerpt ? 4096 : _maxHtml);
    final body = utf8.decode(bytes, allowMalformed: excerpt).trim();
    if (body.contains('\u0000') || body.isEmpty) throw const FormatException();
    if (!excerpt) return body;
    return const LineSplitter().convert(body).where((l) => l.trim().isNotEmpty).take(3).join('\n');
  } catch (_) {
    throw const FormatException();
  }
}

/// A chat history only holds lightweight metadata. An attachment's source is
/// fetched lazily by the viewer, never by a list item or a long-press preview.
class HtmlCard extends StatelessWidget {
  const HtmlCard({super.key, required this.title, required this.summary, this.thumbnail, this.source, this.url, this.size})
    : assert((source == null) != (url == null));
  final String title, summary;
  final String? source;
  final Uri? url, thumbnail;
  final int? size;

  static PageRoute<void>? _active;
  static int _generation = 0;

  Future<void> _open(BuildContext context) async {
    final ticket = ++_generation;
    final old = _active;
    // A queued second tap may outlive the history subtree when the first
    // opaque document finishes opening. Reuse its navigator in that case.
    final navigator = context.mounted ? Navigator.of(context, rootNavigator: true) : old?.navigator;
    if (navigator == null) return;
    // wait for disposal, including the reverse route animation, before
    // allowing another Android platform view to attach.
    if (old != null) {
      if (old.isActive) old.navigator?.removeRoute(old);
      await old.completed;
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!navigator.mounted || ticket != _generation) return;
    final target = context.mounted ? context : navigator.context;
    if (!target.mounted) return;
    final origin = AttachmentOrigin(target);
    final duration = Motion.of(target, Motion.page);
    final route = PageRouteBuilder<void>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, animation, _) => EscapeCloses(
        child: AttachmentMotion(
          origin: origin,
          animation: animation,
          child: MacWindowPage(
            child: Scaffold(
              appBar: AppBar(
                leading: const CloseButton(),
                title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              body: SafeArea(child: VisibleSurface(child: source != null ? _Document(source!) : _Download(url!))),
            ),
          ),
        ),
      ),
    );
    _active = route;
    await navigator.push(route);
    await route.completed;
    if (_active == route) _active = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tooBig = (size ?? 0) > _maxHtml;
    final icon = ColoredBox(
      color: p.botBubble,
      child: Icon(Icons.code_rounded, size: 30, color: p.text),
    );
    return SoftCard(
      onTap: tooBig ? null : () => _open(context),
      padding: const EdgeInsets.all(11),
      child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 72,
                  height: 64,
                  child: thumbnail == null
                      ? icon
                      : hubPicture(
                          thumbnail.toString(),
                          cacheWidth: 280,
                          fit: BoxFit.cover,
                          alignment: Alignment.topLeft,
                          errorBuilder: (_, _, _) => icon,
                        ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      tooBig
                          ? 'HTML은 1MB까지 볼 수 있어요.'
                          : summary.isEmpty
                          ? 'HTML 문서'
                          : summary,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textMuted),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (!tooBig) ...[const SizedBox(width: 6), Icon(Icons.open_in_full, size: 16, color: p.textMuted)],
            ],
          ),
    );
  }
}

class _Download extends StatefulWidget {
  const _Download(this.url);
  final Uri url;
  @override
  State<_Download> createState() => _DownloadState();
}

class _DownloadState extends State<_Download> {
  late Future<String> source = fileText(widget.url);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: source,
    builder: (context, result) {
      if (result.hasError) {
        return PhaseSwitcher(
          phase: LoadPhase.error,
          child: Center(
            child: TextButton(onPressed: () => setState(() => source = fileText(widget.url)), child: const Text('다시 불러오기')),
          ),
        );
      }
      final text = result.data;
      return PhaseSwitcher(
        phase: text == null ? LoadPhase.loading : LoadPhase.content,
        child: text == null ? null : _Document(text),
      );
    },
  );
}

class _Document extends StatefulWidget {
  const _Document(this.source);
  final String source;
  @override
  State<_Document> createState() => _DocumentState();
}

class _DocumentState extends State<_Document> {
  MethodChannel? channel;
  bool ready = false, opening = false, failed = false;
  Json? theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.palette;
    String css(Color c) => '#${c.toARGB32().toRadixString(16).substring(2)}';
    final next = {
      'mode': Theme.of(context).brightness.name,
      'background': css(p.card),
      'text': css(p.text),
      'surface': css(p.background),
      'muted': css(p.textMuted),
      'accent': css(p.link),
      'line': css(p.line),
    };
    if (mapEquals(theme, next)) return;
    theme = next;
    if (ready) _update(channel!);
  }

  Future<void> _update(MethodChannel target, {bool initial = false}) async {
    try {
      await target.invokeMethod<void>(
        'update',
        jsonEncode({'version': 1, 'chat': true, 'theme': theme, if (initial) 'html': widget.source}),
      );
    } on PlatformException {
      if (mounted && target == channel) setState(() => failed = true);
    }
  }

  Future<void> _created(int id) async {
    if (!mounted) return;
    channel?.setMethodCallHandler(null);
    final current = MethodChannel('modori/html/$id');
    channel = current;
    ready = false;
    current.setMethodCallHandler((call) async {
      if (!mounted || current != channel) return;
      if (call.method == 'failed') {
        setState(() => failed = true);
        return;
      }
      // The page has the keyboard once it was clicked.
      if (call.method == 'escape') {
        if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
        return;
      }
      if (call.method == 'ready' && !ready) {
        ready = true;
        await _update(current, initial: true);
        return;
      }
      // No space, repository, chat or app data bindings. A page can only ask
      // for a visible, user-confirmed browser navigation in the full viewer.
      if (!ready || opening || call.method != 'request' || ModalRoute.of(context)?.isCurrent != true) return;
      final raw = call.arguments;
      if (raw is! String || raw.length > 4096) return;
      try {
        final request = jsonDecode(raw);
        if (request is! Json || request['op'] != 'link' || request['version'] != 1 || request['url'] is! String) return;
        opening = true;
        await confirmExternalLink(context, request['url']);
      } on FormatException {
        return;
      } finally {
        opening = false;
      }
    });
    try {
      await current.invokeMethod<void>('start', {'escape': true});
    } on PlatformException {
      if (mounted && current == channel) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => failed || !const {TargetPlatform.android, TargetPlatform.macOS}.contains(defaultTargetPlatform)
      ? TweenAnimationBuilder<double>(
          // The page itself goes at once: its view may already be gone.
          duration: Motion.of(context, Motion.standard),
          curve: Motion.enter,
          tween: Tween(begin: 0, end: 1),
          builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
          child: const Center(child: Text('미리보기를 열 수 없어요.')),
        )
      : defaultTargetPlatform == TargetPlatform.macOS
      ? AppKitView(viewType: 'modori/html', onPlatformViewCreated: _created)
      : AndroidView(
          viewType: 'modori/html',
          onPlatformViewCreated: _created,
          gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
        );
}

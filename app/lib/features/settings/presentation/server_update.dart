import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';

final serverUpdateProvider = NotifierProvider<ServerUpdateController, ServerVersion>(ServerUpdateController.new);

class ServerVersion {
  const ServerVersion(this.phase, {this.current, this.latest, this.target});
  final String phase;
  final String? current, latest, target;
  bool get busy => const {'downloading', 'verifying', 'draining', 'restarting', 'reconnecting'}.contains(phase);
  /// The hub works on as usual until nothing is left to do, which can take hours.
  bool get waiting => phase == 'draining';
  bool get available => latest != null && !busy;
  bool get notify => available || busy;
  String get title => current == null ? '허브 버전' : '허브 $current';
  String get subtitle => switch (phase) {
    'loading' => '허브 정보를 확인하고 있어요',
    'unsupported' => '이 허브는 앱에서 업데이트할 수 없어요',
    'unavailable' => '새 버전을 확인하지 못했어요',
    'downloading' => '$target 다운로드 중',
    'verifying' => '서명과 파일 확인 중',
    'draining' => '하던 일이 끝나면 $target 버전으로 업데이트할게요',
    'restarting' => '허브를 다시 시작하고 있어요',
    'reconnecting' => '다시 연결한 뒤 결과를 확인할게요',
    'rolledBack' => '새 버전이 응답하지 않아 이전 버전으로 복구했어요',
    'failed' => '업데이트를 마치지 못했어요. 현재 버전을 유지해요',
    _ when available => '새 버전 $latest 사용 가능',
    'completed' => '업데이트 완료',
    _ => '최신 버전이에요',
  };
  factory ServerVersion.parse(Map<String, dynamic>? data) {
    final version = data?['version'] as String?;
    if (data?['managed'] != true) return ServerVersion('unsupported', current: version);
    final phase = data!['phase'] as String? ?? 'idle';
    return ServerVersion(
      data['checkFailed'] == true && phase == 'idle' ? 'unavailable' : phase,
      current: version,
      latest: data['latest'],
      target: data['target'],
    );
  }
}

class ServerUpdateController extends Notifier<ServerVersion> {
  Timer? _timer;
  bool checking = false;
  int failures = 0;
  @override
  ServerVersion build() {
    ref.onDispose(() => _timer?.cancel());
    return const ServerVersion('loading');
  }

  Future<void> check({String? version}) async {
    final app = ref.read(appProvider);
    final api = app.repository;
    if (api is! ServerUpdates || app.serverUrl.isEmpty || checking) return;
    if (version != null && (!state.available || version != state.latest)) return;
    checking = true;
    _timer?.cancel();
    if (version != null) state = ServerVersion('downloading', current: state.current, target: version);
    final wasBusy = state.busy;
    try {
      final data = await (api as ServerUpdates).serverUpdate(version: version);
      if (!ref.mounted || api != app.repository) return;
      state = ServerVersion.parse(data);
      failures = 0;
      if (wasBusy && !state.busy) unawaited(app.chat.syncChat(force: true));
    } catch (_) {
      if (!ref.mounted || api != app.repository) return;
      failures++;
      state = ServerVersion(wasBusy && failures < 30 ? 'reconnecting' : 'unavailable', current: state.current, target: state.target);
    } finally {
      checking = false;
      if (ref.mounted && api == app.repository) {
        final delay = state.waiting
            ? const Duration(seconds: 10)
            : state.busy
            ? const Duration(seconds: 2)
            : state.phase == 'unavailable'
            ? const Duration(minutes: 1)
            : const Duration(hours: 1);
        _timer = Timer(delay, () => check());
      }
    }
  }
}

class ServerUpdateTile extends ConsumerWidget {
  const ServerUpdateTile({super.key, this.banner = false});
  final bool banner;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(serverUpdateProvider);
    final app = readApp(context);
    final server = app.serverUrl;
    final controller = ref.read(serverUpdateProvider.notifier);
    Future<void> confirm() async {
      final ok = await openDialog<bool>(
        context: context,
        builder: (ctx) => ModoriDialog(
          title: Text('허브를 ${info.latest} 버전으로 업데이트할까요?'),
          content: Text('$server\n\n모도리가 일하는 중이면 끝난 뒤에 업데이트해요. 그때 연결된 모든 기기에서 잠시 연결이 끊겨요. 허브가 응답하지 않으면 이전 버전으로 돌아가요.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('업데이트 시작')),
          ],
        ),
      );
      if (ok == true && context.mounted && app.serverUrl == server) await controller.check(version: info.latest);
    }

    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.dns_outlined, color: context.palette.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(info.title, style: Theme.of(context).textTheme.titleSmall),
                Text(info.subtitle, style: Theme.of(context).textTheme.bodySmall),
                if (info.busy && !info.waiting) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator()),
              ],
            ),
          ),
          if (info.available)
            TextButton(onPressed: confirm, child: const Text('업데이트'))
          else if (!info.busy && info.phase != 'loading' && info.phase != 'unsupported')
            IconButton(tooltip: '허브 버전 확인', onPressed: () => controller.check(), icon: const Icon(Icons.refresh)),
        ],
      ),
    );
    return banner ? SoftCard(radius: 22, child: body) : body;
  }
}

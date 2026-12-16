import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/settings/data/updater.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';

/// What the update row or banner says, and what its button does next.
({String title, String sub, String? action, VoidCallback? onTap}) updateLine(AppState s, BuildContext context) {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return (title: '앱 업데이트', sub: 'TestFlight에서 새 버전을 확인해 주세요.', action: null, onTap: null);
  }
  final mac = defaultTargetPlatform == TargetPlatform.macOS;
  Future<void> install() async {
    if (!await s.updates.installUpdate() && !mac && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('"이 출처의 앱 설치 허용"을 켠 뒤 설치를 다시 눌러 주세요.')));
    }
  }

  return switch (s.updates.update) {
    UpdateUnknown() => (title: '업데이트 확인', sub: '허브에 올라온 새 버전이 있는지 봐요', action: '확인', onTap: s.updates.checkUpdate),
    UpdateChecking() => (title: '업데이트 확인 중', sub: '허브에 묻고 있어요', action: null, onTap: null),
    UpToDate() => (title: '최신 버전이에요', sub: '새 버전이 올라오면 앱을 켤 때 알려 드려요', action: '다시 확인', onTap: s.updates.checkUpdate),
    UpdateAvailable(:final release) => (title: '새 버전 ${release.versionName}', sub: '${_mb(release.size)} · ${mac ? '설치 전에 확인을 요청해요' : '받은 뒤 설치 화면을 열어요'}', action: '받기', onTap: s.updates.downloadUpdate),
    UpdateDownloading(:final release, :final progress) => (title: '새 버전 ${release.versionName} 받는 중', sub: '${(progress * 100).round()}% · ${_mb(release.size)}', action: null, onTap: null),
    UpdateReady(:final release) => (title: '새 버전 ${release.versionName} 준비됨', sub: '파일 확인(SHA-256)까지 끝났어요', action: '설치', onTap: install),
    UpdateFailed(:final message, :final release) => (title: '업데이트를 못 했어요', sub: message, action: release == null ? '다시 확인' : '다시 받기', onTap: release == null ? s.updates.checkUpdate : s.updates.downloadUpdate),
  };
}

String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';

bool showsBanner(UpdateState u) => u is UpdateAvailable || u is UpdateDownloading || u is UpdateReady || (u is UpdateFailed && u.release != null);

/// Card at the top of the thread when a new build is waiting.
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context,WidgetRef ref) {
ref.watch(updateProvider);

    final s = readApp(context);
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final line = updateLine(s, context);
    final u = s.updates.update;
    return Container(
      key: const ValueKey('update-banner'),
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      decoration: BoxDecoration(color: p.botBubble, borderRadius: BorderRadius.circular(24)),
      child: Column(children: [
        Row(children: [
          Icon(Symbols.system_update, color: p.accent, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.title, style: t.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
              Text(line.sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            ]),
          ),
          if (line.action != null) ...[
            const SizedBox(width: 8),
            FilledButton(key: const ValueKey('update-action'), onPressed: line.onTap, child: Text(line.action!)),
          ],
        ]),
        if (u is UpdateDownloading)
          Padding(
            padding: const EdgeInsets.only(top: 10, right: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: u.progress),
                duration: Motion.of(context, Motion.quick),
                builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 5, color: p.accent, backgroundColor: p.selected),
              ),
            ),
          ),
      ]),
    );
  }
}

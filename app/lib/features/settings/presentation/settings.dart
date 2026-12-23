import 'dart:async';

import 'package:modori/features/chat/presentation/character.dart';

import 'profile.dart';

import 'package:modori/core/network/repository.dart';
import 'package:modori/features/chat/presentation/desktop_pet.dart';
import 'package:modori/features/chat/presentation/progress.dart';
import 'package:modori/features/chat/presentation/rich_message.dart' show openLink;
import 'package:modori/features/knowledge/presentation/knowledge.dart';
import 'package:modori/features/library/presentation/library.dart';

import '../data/hub_address.dart';
import 'app_settings.dart';
import 'server_update.dart';
import 'feature_switch.dart';
import 'home_widgets.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/product.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/state/overview_controller.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/format.dart';
import 'package:modori/core/ui/haptics.dart';
import 'package:modori/core/ui/mac_controls.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/settings/presentation/settings_controller.dart';
import 'package:modori/features/settings/presentation/update_banner.dart';

/// Settings: a sheet from the bottom with a search field and grouped rounded cards.
Future<void> showSettings(BuildContext context) {
  final app = readApp(context);
  if (!isMac) app.goHome();
  return isMac
      ? macSheet(context, (_) => const SettingsSheet())
      : showModalBottomSheet<void>(
          context: context,
          sheetAnimationStyle: Motion.sheet(context),
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => const FractionallySizedBox(heightFactor: 0.94, child: SettingsSheet()),
        );
}

typedef _Item = ({String label, Widget row});

class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({super.key, this.sponsor = sponsorUrl, this.privacy = privacyUrl, this.relay = pushRelay});

  /// Page that supports the developer, from branding.json. Empty hides the row.
  final String sponsor;

  /// What the operator of this build receives, from branding.json. Empty hides the row.
  final String privacy;

  /// Server that wakes the phone, from branding.json. Empty means this build uses none.
  final String relay;

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  TextEditingController? _url;
  Future<String>? _version;
  String? _probe;
  String _query = '';

  EngineChoices? _engines;
  bool _choosing = false;
  final _open = <String>{};
  String? _engineProblem;

  /// What the phone says about its registration with the relay. See PushRelay.state.
  String? _relay;
  Timer? _relayAgain;

  bool get _usesRelay =>
      widget.relay.isNotEmpty &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _checkRelay() async {
    if (!_usesRelay) return;
    String? state;
    try {
      state = await const MethodChannel('modori/alerts').invokeMethod<String>('relay');
    } on PlatformException {
      // The row then says only what is sent.
    } on MissingPluginException {
      // Same.
    }
    if (!mounted) return;
    setState(() => _relay = state);
    // The phone registers in the background, usually within seconds.
    _relayAgain?.cancel();
    if (state == 'unregistered') _relayAgain = Timer(const Duration(seconds: 5), _checkRelay);
  }

  String? get _relayProblem => switch (_relay) {
    null || 'off' || 'ok' => null,
    'offline' => '허브에 닿지 않아 알림 상태를 확인하지 못했어요.',
    'unsupported' => '이 허브는 앱이 꺼져 있을 때의 알림을 아직 지원하지 않아요. 허브를 업데이트해 주세요.',
    'unregistered' || 'expired' => '폰을 등록하고 있어요. 계속 이렇게 보이면 알림을 껐다 켜 주세요.',
    'limit' => '오늘 보낼 수 있는 알림을 다 썼어요. 한국 시각 오전 9시부터 다시 와요.',
    _ => '알림 서버에 닿지 않아 알림이 늦을 수 있어요. 대화는 그대로 쓸 수 있어요.',
  };

  @override
  void initState() {
    super.initState();
    unawaited(_checkRelay());
    unawaited(_loadEngines());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _url ??= TextEditingController(text: readApp(context).serverUrl);
  }

  @override
  void dispose() {
    _relayAgain?.cancel();
    _url?.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final s = readApp(context);
    setState(() => _probe = '확인 중');
    final url = hubOrigin(_url!.text);
    if (url == null) {
      setState(() => _probe = '주소를 확인해 주세요');
      return;
    }
    try {
      await s.connectServer(url);
      if (mounted) setState(() => _probe = '연결됨');
      unawaited(_checkRelay());
      unawaited(_loadEngines());
    } catch (e) {
      if (mounted) setState(() => _probe = '연결 안 됨');
    }
  }

  Future<void> _loadEngines() async {
    final api = readApp(context).repository;
    if (api is! EnginesApi) return;
    try {
      final choices = await (api as EnginesApi).engines();
      if (mounted && api == readApp(context).repository) setState(() => _engines = choices);
    } on Object {
      // An unreachable hub keeps what was shown.
    }
  }

  Future<void> _chooseEngine(EngineChoice choice) async {
    final api = readApp(context).repository as EnginesApi;
    final ok = await openDialog<bool>(
      context: context,
      builder: (ctx) => ModoriDialog(
        title: Text('${choice.name}로 바꿀까요?'),
        content: Text(
          [
            if (choice.signedIn == false) '허브 컴퓨터에서 ${choice.name}에 로그인되어 있지 않은 것 같아요. 먼저 로그인해 주세요.',
            if (choice.memory == false) '${choice.name}에는 아직 기억을 연결할 수 없어요. 나와 사람들에 대해 저장한 것을 모르고 답해요.',
            '최근 대화를 전해 주고 이어서 답해요. 연결한 도구와 권한은 AI마다 따로 설정되어 있어서, 되던 일이 안 될 수 있어요.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('바꾸기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _choosing = true);
    String? problem;
    try {
      await api.chooseEngine(choice.id);
    } catch (_) {
      problem = 'AI를 바꾸지 못했어요. 허브 연결을 확인해 주세요.';
    }
    if (!mounted) return;
    setState(() {
      _choosing = false;
      _engineProblem = problem;
    });
    await _loadEngines();
  }

  Widget _engineRow(EngineChoices choices, TextStyle muted) {
    final current = choices.engines.where((e) => e.id == choices.current).firstOrNull;
    return PopupMenuButton<EngineChoice>(
      key: const ValueKey('settings-engine'),
      tooltip: '대화에 쓰는 AI',
      enabled: !_choosing,
      position: PopupMenuPosition.under,
      onSelected: (choice) {
        if (choice.id != choices.current) _chooseEngine(choice);
      },
      itemBuilder: (_) => [
        for (final e in choices.engines)
          CheckedPopupMenuItem(
            value: e,
            enabled: e.installed,
            checked: e.id == choices.current,
            child: Text(
              !e.installed
                  ? '${e.name} · 설치 안 됨'
                  : e.signedIn == false
                  ? '${e.name} · 로그인 필요'
                  : e.memory == false
                  ? '${e.name} · 기억 없음'
                  : e.name,
            ),
          ),
      ],
      child: _Row(
        icon: Symbols.smart_toy,
        label: '대화에 쓰는 AI',
        sub:
            _engineProblem ??
            (current?.signedIn == false
                ? '허브 컴퓨터에서 로그인해 주세요.'
                : current?.memory == false
                ? '저장한 기억을 모르고 답해요.'
                : null),
        trailing: Text(current?.name ?? '', style: muted),
        chevron: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pref = ref.watch(settingsProvider);
    ref.watch(overviewProvider);
    ref.watch(updateProvider);
    final pet = ref.watch(petProvider);

    final s = readApp(context);
    final p = context.palette;
    final t = Theme.of(context).textTheme;

    final muted = t.bodyLarge!.copyWith(color: p.textMuted);

    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    // Only a relay can wake an iPhone.
    final noPush = ios && widget.relay.isEmpty;
    final up = updateLine(s, context);
    final product = productName(View.of(context).platformDispatcher.locale);
    void page(Widget child) {
      if (isMac) {
        macSheet(context, (_) => child, width: 620);
      } else {
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => child));
      }
    }

    _Item choice<T>(
      String label,
      IconData icon,
      T value,
      Map<T, String> values,
      ValueChanged<T> set, {
      String? sub,
      Widget Function(T)? leading,
      String words = '',
    }) => (
      label: '$label $words',
      row: PopupMenuButton<T>(
        tooltip: label,
        initialValue: value,
        onSelected: set,
        position: PopupMenuPosition.under,
        itemBuilder: (_) => [
          for (final e in values.entries)
            CheckedPopupMenuItem(
              value: e.key,
              checked: value == e.key,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (leading != null) ...[leading(e.key), const SizedBox(width: 8)],
                  Text(e.value),
                ],
              ),
            ),
        ],
        child: _Row(
          icon: icon,
          label: label,
          sub: sub,
          trailing: Text(values[value] ?? '기본', style: muted),
          chevron: true,
        ),
      ),
    );
    final settings = appSettings(s);
    List<AppSetting> of(String group) => [
      for (final setting in settings)
        if (setting.group == group) setting,
    ];
    void choose(AppSetting setting, Object value) {
      unawaited(ref.read(settingsSyncProvider).choose(setting, value));
      // The choice was felt as it was before.
      if (setting.id == 'hapticStrength') Haptics.play(Touch.tap, Impact.medium);
    }

    _Item option(AppSetting setting, {String? sub, Object? value, bool enabled = true, Widget Function(Object)? leading}) => setting.toggle && setting.options[true] == '켬'
        ? (
            label: '${setting.name} ${setting.words}',
            row: _Row(
              key: ValueKey('setting-${setting.id}'),
              icon: setting.icon,
              label: setting.name,
              sub: sub,
              trailing: setting.id == 'characterMotion'
                  ? ValueListenableBuilder(
                      valueListenable: CharacterRuntime.powerSaving,
                      builder: (context, _, _) {
                        final reduced = MediaQuery.disableAnimationsOf(context);
                        return Switch(value: !reduced && setting.read() == true, onChanged: reduced ? null : (v) => choose(setting, v));
                      },
                    )
                  : Switch(value: (value ?? setting.read()) == true, onChanged: enabled ? (v) => choose(setting, v) : null),
            ),
          )
        : choice(setting.name, setting.icon, setting.read(), setting.options, (v) => choose(setting, v), sub: sub, leading: leading, words: setting.words);

    /// The ones that are seldom needed stay behind one row.
    List<_Item> folded(String group, {bool on = true}) {
      final all = of(group);
      final more = [
        for (final setting in all)
          if (setting.more) option(setting),
      ];
      final open = _open.contains(group) || _query.isNotEmpty;
      return [
        for (final setting in all)
          if (!setting.more && (on || setting == all.first)) option(setting),
        if (on && more.isNotEmpty && _query.isNotEmpty) ...more,
        if (on && more.isNotEmpty && _query.isEmpty)
          (
            label: '',
            row: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Row(
                  key: ValueKey('more-$group'),
                  icon: Symbols.tune,
                  label: '고급',
                  sub: open ? null : [for (final setting in all) if (setting.more) setting.name].take(2).join(', ') + (more.length > 2 ? ' 등 ${more.length}가지' : ''),
                  trailing: Icon(open ? Symbols.expand_less : Symbols.expand_more, size: 20, color: p.textMuted),
                  onTap: () => setState(() => open ? _open.remove(group) : _open.add(group)),
                ),
                Unfold(
                  child: open
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final item in more) ...[InsetLine(indent: isMac ? 40 : 54), item.row],
                          ],
                        )
                      : null,
                ),
              ],
            ),
          ),
      ];
    }

    final shared = context.assistant.settings == null ? null : '모든 기기에서 함께 써요. ${context.assistant.name}에게 말해도 바꿀 수 있어요.';
    final groups = <(String, List<_Item>, String?)>[
      if (s.repository is ProfileApi)
        (
          '비서',
          [
            (
              label: '비서 프로필 캐릭터 사진 이름 호칭 말투 색상',
              row: _Row(
                icon: Symbols.face,
                leading: pet.out ? null : Character.profile(size: isMac ? 32 : 40),
                label: '비서 프로필',
                sub: context.assistant.name,
                chevron: true,
                onTap: () => page(const ProfileEditor()),
              ),
            ),
            if (canOpenKnowledge(context.assistant, s.repository))
              (
                label: '$knowledgeTitle 기억 개인 정보 사람들 확인할 기억 생일 주소',
                row: _Row(
                  icon: Symbols.person_book,
                  label: knowledgeTitle,
                  sub: context.assistant.waiting == 0 ? null : '확인할 기억 ${context.assistant.waiting}개',
                  chevron: true,
                  onTap: () => page(const KnowledgeScreen()),
                ),
              ),
          ],
          '모든 기기에서 함께 사용해요.',
        ),
      if (_engines case final choices?)
        (
          '연결된 AI',
          [(label: '대화에 쓰는 AI 엔진 Claude 클로드 Codex 코덱스 omo pi agy Antigravity 안티그래비티', row: _engineRow(choices, muted))],
          '대화와 기억은 그대로 이어져요. 하던 일이 있으면 마친 뒤에 바뀌어요.',
        ),
      (
        '모양',
        [
          for (final setting in of('모양'))
            option(
              setting,
              leading: setting.id == 'accent'
                  ? (c) => CircleAvatar(radius: 7, backgroundColor: c == 0 ? context.assistant.color ?? p.accent : Color(c as int))
                  : null,
            ),
        ],
        '이 기기에만 적용돼요.',
      ),
      if (of('진동').isNotEmpty) ('진동', folded('진동', on: s.settings.value('haptics') == true), shared),
      ('움직임', folded('움직임'), shared),
      (
        '대화',
        [
          if (s.repository is ProfileApi)
            choice(
              '전달 표시',
              Symbols.mark_chat_read,
              context.assistant.receiptIcon,
              receiptStyles,
              (v) => setReceipt(context, v),
              sub: '모든 기기',
              leading: (v) => receiptGlyph(context, v),
            ),
          for (final setting in of('대화'))
            switch (setting.id) {
              'desktopPet' => option(
                setting,
                sub: pet.failed
                    ? '바탕화면에 띄우지 못했어요. 스위치를 다시 켜 주세요.'
                    : pet.out
                    ? '바탕화면에 나와 있어요. 앱 안에서는 보이지 않아요.'
                    : '창 위를 걷고, 졸고, 답이 오면 알려 줘요.',
                value: pet.out,
              ),
              'enterSends' => option(setting, sub: pref.enterSends ? '⌘Enter로 줄바꿈' : '⌘Enter로 전송'),
              _ => option(setting),
            },
        ],
        null,
      ),
      (
        '알림',
        [
          (
            label: '알림 푸시',
            row: _Row(
              icon: noPush ? Symbols.notifications_off : Symbols.notifications,
              label: '채팅과 질문 알림',
              sub: noPush
                  ? '이 버전은 백그라운드 알림을 지원하지 않아요.'
                  : s.settings.notifications
                  ? '알림 피드는 조용히 받습니다.'
                  : isMac
                  ? '시스템 설정에서 $product 앱의 알림 권한을 확인해 주세요.'
                  : ios
                  ? '알림이 꺼져 있어요. iPhone 설정에서 $product 앱의 알림 권한을 확인해 주세요.'
                  : '알림이 꺼져 있어요. 안드로이드 알림 권한을 확인해 주세요.',
              trailing: noPush
                  ? null
                  : Switch(
                      value: s.settings.notifications,
                      onChanged: (on) => s.settings.setNotifications(on).then((_) => _checkRelay()),
                    ),
            ),
          ),
          if (_usesRelay && _relay != 'direct')
            (
              label: '알림 전달 서버 개인 정보',
              row: _Row(
                key: const ValueKey('settings-relay'),
                icon: Symbols.cell_tower,
                label: '알림이 오는 길',
                sub:
                    '앱이 꺼져 있을 때는 새 소식이 있다는 신호만 ${Uri.parse(widget.relay).host}과 ${ios ? 'Apple를' : 'Google을'} 거쳐 와요. '
                    '메시지 내용, 제목, 이름은 보내지 않아요.',
                below: _relayProblem == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(_relayProblem!, style: t.bodySmall!.copyWith(color: p.text)),
                      ),
              ),
            ),
          if (!noPush)
            for (final setting in of('알림')) option(setting, sub: setting.about, enabled: s.settings.notifications),
        ],
        null,
      ),
      (
        '기능',
        [
          for (final feature in context.assistant.features)
            (
              label: '${feature.name} 켜기 끄기',
              row: _Row(
                icon: switch (feature.id) {
                  'usage' => Symbols.monitoring,
                  'library' => Symbols.calendar_month,
                  _ => Symbols.extension,
                },
                label: feature.name,
                trailing: FeatureSwitch(feature.id, feature.on),
              ),
            ),
          if (Theme.of(context).platform == TargetPlatform.android)
            (
              label: '홈 화면 위젯 추가',
              row: _Row(
                icon: Symbols.widgets,
                label: '홈 화면 위젯',
                chevron: true,
                onTap: () => page(
                  HomeWidgetsScreen(
                    onChat: () {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      s.chat.openRoom('chat', conversation: true);
                    },
                  ),
                ),
              ),
            ),
          if (canOpenAutomations(context.assistant, s.repository))
            (
              label: '$automationTitle 시간 맞춰 계속 지켜보기 예약된 일 일정 감시',
              row: _Row(
                icon: Symbols.event,
                label: automationTitle,
                chevron: true,
                onTap: () => page(LibraryScreen(api: s.repository as LibraryApi, memories: false)),
              ),
            ),
        ],
        null,
      ),
      (
        '허브 연결',
        [
          if (s.repository is ServerUpdates) (label: '허브 버전 업데이트', row: const ServerUpdateTile()),
          (
            label: '허브 주소',
            row: _Row(
              icon: Symbols.dns,
              label: '허브 주소',
              below: TextField(
                key: const ValueKey('server-url'),
                controller: _url,
                keyboardType: TextInputType.url,
                style: t.bodyLarge,
                onSubmitted: (_) => _check(),
                onChanged: (_) => setState(() => _probe = '저장 전'),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.only(top: 4),
                  hintText: AppState.initialServer.isEmpty ? '내-컴퓨터.….ts.net' : AppState.initialServer,
                  hintStyle: t.bodyMedium!.copyWith(color: p.textMuted),
                ),
              ),
            ),
          ),
          (
            label: '연결 확인',
            row: _Row(
              icon: Symbols.wifi_tethering,
              label: '저장하고 연결 확인',
              sub: s.dashboard == null ? null : '마지막 갱신 ${kstTime(s.dashboard!.generatedAt)}',
              onTap: _check,
              trailing: Text(
                _probe ??
                    (s.error != null
                        ? '연결 오류'
                        : s.dashboard != null
                        ? '연결됨'
                        : '확인 전'),
                style: muted,
              ),
            ),
          ),
        ],
        isMac
            ? 'Mac에서 Tailscale을 켜 주세요.'
            : ios
            ? '허브에 연결하려면 Tailscale 앱에서 같은 네트워크에 연결해 주세요.'
            : 'Tailscale 안에서만 열려요. 폰의 Tailscale을 "항상 켜기"로 두면 끊김이 줄어요.',
      ),
      (
        '앱 정보',
        [
          if (s.installer != null)
            (
              label: '$product 앱 정보 현재 버전 빌드',
              row: _Row(
                icon: Symbols.info,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset('assets/images/app-icon.png', width: 36, height: 36),
                ),
                label: product,
                trailing: FutureBuilder<String>(
                  future: _version ??= s.installer!.versionLabel(),
                  builder: (_, v) => Text(v.data ?? '—', style: muted),
                ),
              ),
            ),
          (
            label: '캐시 비우기 이미지',
            row: _Row(
              icon: Symbols.cleaning_services,
              label: '이미지 캐시 비우기',
              sub: '열어 둔 사진과 작성 중인 첨부는 유지해요.',
              trailing: Text('${(PaintingBinding.instance.imageCache.currentSizeBytes / 1048576).toStringAsFixed(1)} MB', style: muted),
              onTap: () {
                PaintingBinding.instance.imageCache.clear();
                setState(() {});
              },
            ),
          ),
          (
            label: '앱 업데이트 버전',
            row: _Row(
              key: const ValueKey('settings-update'),
              icon: Symbols.system_update,
              label: up.title,
              sub: up.sub,
              onTap: up.onTap,
              trailing: up.action == null ? null : Text(up.action!, style: muted.copyWith(color: p.link)),
            ),
          ),
          if (widget.privacy.isNotEmpty)
            (
              label: '개인정보 안내 처리 방침',
              row: _Row(
                key: const ValueKey('settings-privacy'),
                icon: Symbols.policy,
                label: '개인정보 안내',
                trailing: Icon(Symbols.open_in_new, size: 20, color: p.textMuted),
                onTap: () => openLink(widget.privacy),
              ),
            ),
          if (!ios && widget.sponsor.isNotEmpty)
            (
              label: '개발자 후원하기',
              row: _Row(
                key: const ValueKey('settings-sponsor'),
                icon: Symbols.favorite,
                label: '개발자 후원하기',
                trailing: Icon(Symbols.open_in_new, size: 20, color: p.textMuted),
                onTap: () => openLink(widget.sponsor),
              ),
            ),
        ],
        null,
      ),
    ];

    // Nothing else works before the address is there.
    final order = [if (s.serverUrl.isEmpty) '허브 연결', '비서', '모양', '진동', '움직임', '대화', '알림', '기능', '허브 연결', '앱 정보'];
    groups.sort((a, b) => order.indexOf(a.$1).compareTo(order.indexOf(b.$1)));
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final (title, items, note) in groups)
        if (items.any((x) => x.label.toLowerCase().contains(q)))
          (
            title,
            [
              for (final x in items)
                if (x.label.toLowerCase().contains(q)) x.row,
            ],
            q.isEmpty ? note : null,
          ),
    ];

    return Column(
      children: [
        if (isMac)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 2),
            child: Row(
              children: [
                Expanded(child: Text('설정', style: t.titleLarge)),
                FilledButton(key: const ValueKey('settings-done'), onPressed: () => Navigator.of(context).pop(), child: const Text('완료')),
              ],
            ),
          )
        else
          SizedBox(
            height: 52,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text('설정', style: t.titleMedium!.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
                Positioned(
                  right: 16,
                  child: FloatSurface(
                    child: InkWell(
                      key: const ValueKey('settings-done'),
                      customBorder: const StadiumBorder(),
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Text('완료', style: t.bodyLarge!.copyWith(fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: TextField(
            key: const ValueKey('settings-search'),
            onChanged: (v) => setState(() => _query = v),
            style: t.bodyLarge,
            decoration: isMac
                ? macSearch(context, '설정 검색')
                : floatField(
                    context,
                    InputDecoration(
                      isDense: true,
                      hintText: '설정 검색',
                      hintStyle: muted,
                      prefixIcon: Icon(Symbols.search, color: p.textMuted),
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
          ),
        ),
        Expanded(
          child: ScrollEdge(color: isMac && Theme.of(context).brightness == Brightness.dark ? p.background : p.sidebar, child: NextFrame(child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Text("'$q'에 맞는 설정이 없어요", textAlign: TextAlign.center, style: muted),
                ),
              for (final (title, rows, note) in shown) ...[
                Padding(
                  padding: isMac ? const EdgeInsets.fromLTRB(4, 16, 4, 6) : const EdgeInsets.fromLTRB(16, 26, 16, 10),
                  child: Text(title, style: t.bodyMedium!.copyWith(color: p.textMuted)),
                ),
                _Group(rows: rows),
                if (note != null)
                  Padding(
                    padding: isMac ? const EdgeInsets.fromLTRB(4, 6, 4, 0) : const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(note, style: t.bodySmall),
                  ),
              ],
            ],
          ))),
        ),
      ],
    );
  }
}

// One white group. A faint line between rows starts where the label starts.
class _Group extends StatelessWidget {
  const _Group({required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Material(
    color: context.palette.card,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(isMac ? 12 : 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) InsetLine(indent: isMac ? 40 : 54),
          row,
        ],
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    this.leading,
    required this.icon,
    required this.label,
    this.sub,
    this.trailing,
    this.below,
    this.onTap,
    this.chevron = false,
  });
  final Widget? leading;
  final IconData icon;
  final String label;
  final String? sub;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: isMac ? 44 : 64),
      child: Padding(
        padding: isMac ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8) : const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            leading ?? Icon(icon, size: isMac ? 18 : 24, color: p.text),
            SizedBox(width: isMac ? 10 : 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: isMac ? t.bodyLarge : t.bodyLarge!.copyWith(fontSize: 17)),
                  if (sub != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(sub!, style: t.bodySmall),
                    ),
                  ?below,
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            if (chevron) Icon(Symbols.chevron_right, size: 20, color: p.textMuted),
          ],
        ),
      ),
    );
    return onTap == null ? content : InkWell(onTap: onTap, child: content);
  }
}

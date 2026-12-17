import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/notice.dart';
import 'package:modori/core/ui/surface.dart';
import 'package:modori/core/ui/theme.dart';

/// Android draws and refreshes home-screen widgets without Flutter. The app
/// lists them, asks the launcher to place one and passes on change events.
const homeWidgets = OptionalMethodChannel('modori/widgets');

class HomeWidgetsScreen extends StatefulWidget {
  const HomeWidgetsScreen({super.key, required this.onChat});
  final VoidCallback onChat;
  @override
  State<HomeWidgetsScreen> createState() => _HomeWidgetsScreenState();
}

class _HomeWidgetsScreenState extends State<HomeWidgetsScreen> with WidgetsBindingObserver {
  List<Map<Object?, Object?>>? widgets;
  bool online = true, canPin = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The launcher confirms placement over the app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  // Previews are pictures drawn in the current theme.
  @override
  void didChangePlatformBrightness() => load();

  Future<void> load() async {
    Map<Object?, Object?>? reply;
    try {
      reply = await homeWidgets.invokeMethod<Map<Object?, Object?>>('list');
    } on PlatformException {
      reply = null;
    }
    if (!mounted) return;
    setState(() {
      online = reply?['online'] == true;
      canPin = reply?['canPin'] == true;
      widgets = (reply?['widgets'] as List?)?.cast<Map<Object?, Object?>>() ?? const [];
    });
  }

  void say(String text) => showNotice(context, text);

  Future<void> add(Object? id) async {
    final asked = await homeWidgets.invokeMethod<bool>('pin', id) == true;
    if (!asked && mounted) say('홈 화면을 길게 눌러 위젯에서 추가해 주세요.');
  }

  Future<void> style(Object? id, String background) async {
    final saved = await homeWidgets.invokeMethod<bool>('style', {'id': id, 'background': background}) == true;
    if (!mounted) return;
    if (!saved) say('배경을 바꾸지 못했어요. 서버 연결을 확인해 주세요.');
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final list = widgets;
    final muted = Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 13, color: context.palette.textMuted);
    const hint = '새 위젯은 채팅에서 만들어 달라고 말해 주세요.';
    return Scaffold(
      appBar: AppBar(title: const Text('위젯')),
      body: PhaseSwitcher(
        phase: list == null
            ? LoadPhase.loading
            : list.isNotEmpty
            ? LoadPhase.content
            : online
            ? LoadPhase.empty
            : LoadPhase.error,
        child: list == null
          ? null
          : RefreshIndicator(
              onRefresh: load,
              child: LayoutBuilder(
                builder: (context, box) => ListView(
                  padding: EdgeInsets.symmetric(horizontal: ((box.maxWidth - 448) / 2).clamp(16, double.infinity), vertical: 8),
                  children: [
                    if (!online)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text('서버에 연결하지 못했어요. 저장된 내용이에요.', style: muted, textAlign: TextAlign.center),
                      ),
                    for (final item in list)
                      Padding(
                        key: ValueKey('${item['id']}'),
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _Card(item: item, onAdd: () => add(item['id']), onStyle: online ? (v) => style(item['id'], v) : null),
                      ),
                    if (list.isNotEmpty || online)
                      Padding(
                        padding: EdgeInsets.only(top: list.isEmpty ? box.maxHeight * .3 : 8, bottom: 16),
                        child: Text(hint, style: muted, textAlign: TextAlign.center),
                      ),
                    if (list.isEmpty && online)
                      Center(
                        child: FilledButton(onPressed: widget.onChat, child: const Text('채팅으로 가기')),
                      ),
                  ],
                ),
              ),
            ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.item, required this.onAdd, required this.onStyle});
  final Map<Object?, Object?> item;
  final VoidCallback onAdd;
  final ValueChanged<String>? onStyle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = Theme.of(context).textTheme;
    final preview = item['preview'] as Uint8List?;
    final about = '${item['about'] ?? ''}';
    final opacity = item['background'] as int? ?? 100;
    final background = switch (opacity) {
      >= 100 => 'paper',
      0 => 'clear',
      _ => 'half',
    };
    return SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // A transparent widget needs something behind it to be seen.
                Container(
                  width: 112,
                  height: 100,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: p.background,
                    borderRadius: BorderRadius.circular(16),
                    gradient: opacity >= 100
                        ? null
                        : const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xff8c97ad), Color(0xff59637a)],
                          ),
                  ),
                  child: preview == null
                      ? null
                      : Image.memory(preview, fit: BoxFit.fill, gaplessPlayback: true, excludeFromSemantics: true),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${item['title']}', style: t.titleMedium),
                      const SizedBox(height: 4),
                      Text(about.isEmpty ? '내용이 바뀌면 바로 갱신돼요' : about, style: t.bodySmall!.copyWith(fontSize: 13, color: p.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text('배경', style: t.bodyMedium!.copyWith(color: p.textMuted)),
                _Backgrounds(value: background, onChanged: onStyle),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onAdd, child: const Text('홈 화면에 추가')),
          ],
        ),
    );
  }
}

class _Backgrounds extends StatelessWidget {
  const _Backgrounds({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 13);
    return DecoratedBox(
      decoration: ShapeDecoration(color: p.inputFill, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (id, label) in const [('paper', '종이'), ('half', '반투명'), ('clear', '투명')])
              Semantics(
                button: true,
                selected: id == value,
                child: Material(
                  color: id == value ? p.card : Colors.transparent,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onChanged == null || id == value ? null : () => onChanged!(id),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      child: Text(
                        label,
                        style: style.copyWith(color: id == value ? p.text : p.textMuted, fontWeight: id == value ? FontWeight.w500 : null),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart' show Json;
import 'package:modori/features/knowledge/presentation/known_dialog.dart' show openOrigin;

/// Adds something, or changes [plan]. True when the hub has it.
Future<bool> editPlan(BuildContext context, [Plan? plan]) async =>
    await openDialog<bool>(context: context, builder: (_) => _PlanDialog(plan)) ?? false;

/// Reminders set in the chat that none of the choices here describes.
const _own = 1 << 20, _none = 1 << 21;

class _PlanDialog extends StatefulWidget {
  const _PlanDialog(this.plan);
  final Plan? plan;

  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  late final Plan? plan = widget.plan;
  late final title = TextEditingController(text: plan?.title);
  late final place = TextEditingController(text: plan?.place);
  late final person = TextEditingController(text: plan?.person);
  late DateTime? date = plan?.due;
  late TimeOfDay? time = plan?.due == null || plan!.allDay ? null : TimeOfDay.fromDateTime(plan!.due!);
  late String repeat = plan?.repeat ?? '';
  late int ring = _chosen();
  bool busy = false;
  String? error;

  Map<int, String> get _choices => time == null ? dayReminders : timedReminders;

  int _chosen() {
    final before = plan?.due == null ? null : plan!.before;
    if (before == null) return time == null ? 540 : -60;
    if (before.isEmpty) return _none;
    return before.length == 1 && _choices.containsKey(before.first) ? before.first : _own;
  }

  @override
  void dispose() {
    title.dispose();
    place.dispose();
    person.dispose();
    super.dispose();
  }

  DateTime? get _due => date == null ? null : DateTime(date!.year, date!.month, date!.day, time?.hour ?? 0, time?.minute ?? 0);

  /// Said before it is saved, not found out by silence.
  bool get _tooLate =>
      _due != null && repeat.isEmpty && _choices.containsKey(ring) && _due!.add(Duration(minutes: ring)).isBefore(DateTime.now());

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = date != null && date!.isBefore(now) ? date! : now;
    final day = await showDatePicker(context: context, initialDate: date ?? now, firstDate: first, lastDate: DateTime(now.year + 20));
    if (day != null && mounted) setState(() => date = day);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: time ?? const TimeOfDay(hour: 9, minute: 0));
    if (picked != null && mounted) _setTime(picked);
  }

  void _setTime(TimeOfDay? value) => setState(() {
    final changes = (value == null) != (time == null);
    time = value;
    if (changes && ring != _none) ring = value == null ? 540 : -60;
  });

  void save() {
    if (title.text.trim().isEmpty) return;
    final due = _due;
    String two(int n) => '$n'.padLeft(2, '0');
    final day = due == null ? '' : '${due.year}-${two(due.month)}-${two(due.day)}';
    final text = due == null || time == null ? day : '${day}T${two(due.hour)}:${two(due.minute)}';
    final same = plan != null && plan!.due == due && plan!.allDay == (due != null && time == null);
    send({
      'action': 'save',
      if (plan != null) 'id': plan!.id else 'kind': time == null ? 'todo' : 'appointment',
      'title': title.text.trim(),
      'place': place.text.trim(),
      'person': person.text.trim(),
      // The hub refuses a time that is over, but not a new name for what is late.
      if (!same) 'due': text,
      if ((plan?.repeat ?? '') != (due == null ? '' : repeat)) 'repeat': due == null ? '' : repeat,
      if (due != null && ring != _own) 'before': [if (ring != _none) ring],
    });
  }

  Future<void> send(Json change) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await (readApp(context).repository as PlansApi).changePlan(change);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      final due = _due;
      final over = due != null && (time == null ? due.add(const Duration(days: 1)) : due).isBefore(DateTime.now());
      setState(() {
        busy = false;
        error = over ? '이미 지난 때예요. 앞으로 올 날짜와 시각을 골라 주세요.' : '저장하지 못했어요. 허브 연결을 확인해 주세요.';
      });
    }
  }

  Widget _picker({required String id, required String text, required VoidCallback onTap, VoidCallback? onClear}) => InputDecorator(
    decoration: InputDecoration(
      suffixIcon: onClear == null
          ? null
          : IconButton(
              key: ValueKey('$id-clear'),
              tooltip: '비우기',
              onPressed: busy ? null : onClear,
              icon: const Icon(Icons.close, size: 18),
            ),
    ),
    child: InkWell(key: ValueKey(id), onTap: busy ? null : onTap, child: Text(text)),
  );

  Widget _field(String label, String id, TextEditingController controller, {String? hint, bool focus = false}) => LabeledInput(
    label: label,
    child: TextField(
      key: ValueKey(id),
      controller: controller,
      enabled: !busy,
      autofocus: focus,
      maxLength: 100,
      buildCounter: LabeledInput.counter,
      decoration: InputDecoration(hintText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.palette, t = Theme.of(context).textTheme;
    final now = DateTime.now();
    final open = plan == null || plan!.state == 'open';
    const gap = SizedBox(height: 14);
    // Side by side, a date and a time with their buttons do not fit a phone.
    final narrow = MediaQuery.sizeOf(context).width < 480;
    final day = LabeledInput(
      label: '날짜',
      child: _picker(
        id: 'plan-date',
        text: date == null ? '정하지 않음' : dateText(date!, now),
        onTap: _pickDate,
        onClear: date == null ? null : () => setState(() => date = time = null),
      ),
    );
    final clock = LabeledInput(
      label: '시각',
      child: _picker(
        id: 'plan-time',
        text: time == null ? '하루 종일' : timeText(_due ?? now),
        onTap: _pickTime,
        onClear: time == null ? null : () => _setTime(null),
      ),
    );
    return ModoriDialog(
      form: true,
      title: Text(plan == null ? '약속이나 할 일 추가' : '약속과 할 일'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field('무엇', 'plan-title', title, hint: '치과', focus: plan == null),
          gap,
          if (narrow || date == null) ...[
            day,
            if (date != null) ...[gap, clock],
          ] else
            Row(
              children: [
                Expanded(flex: 3, child: day),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: clock),
              ],
            ),
          if (date != null) ...[
            gap,
            LabeledInput(
              label: '알림',
              child: DropdownButtonFormField<int>(
                key: ValueKey('plan-ring-${time == null}'),
                initialValue: ring,
                isExpanded: true,
                items: [
                  if (ring == _own) DropdownMenuItem(value: _own, child: Text('대화에서 정한 때 ${plan!.before.length}번')),
                  for (final MapEntry(key: minutes, value: name) in _choices.entries) DropdownMenuItem(value: minutes, child: Text(name)),
                  const DropdownMenuItem(value: _none, child: Text('알리지 않음')),
                ],
                onChanged: busy ? null : (v) => setState(() => ring = v!),
              ),
            ),
            if (_tooLate)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('이 알림 시각은 이미 지나서 울리지 않아요.', style: t.bodySmall!.copyWith(color: p.danger)),
              ),
            gap,
            LabeledInput(
              label: '되풀이',
              child: DropdownButtonFormField<String>(
                key: const ValueKey('plan-repeat'),
                initialValue: repeat,
                isExpanded: true,
                items: [for (final MapEntry(:key, :value) in repeats.entries) DropdownMenuItem(value: key, child: Text(value))],
                onChanged: busy ? null : (v) => setState(() => repeat = v!),
              ),
            ),
          ],
          gap,
          _field('어디서', 'plan-place', place),
          gap,
          _field('누구와', 'plan-person', person),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(error!, style: t.bodySmall!.copyWith(color: p.danger)),
            ),
          if (plan case final plan?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 4,
                children: [
                  if (open) ...[
                    TextButton(
                      key: const ValueKey('plan-finish'),
                      onPressed: busy ? null : () => send({'action': 'done', 'id': plan.id}),
                      child: Text(plan.repeat == null ? '완료' : '이번 것 완료'),
                    ),
                    TextButton(
                      key: const ValueKey('plan-cancel'),
                      onPressed: busy ? null : () => send({'action': 'cancel', 'id': plan.id}),
                      child: Text(plan.repeat == null ? '취소됐어요' : '되풀이 끝내기'),
                    ),
                  ] else
                    TextButton(
                      key: const ValueKey('plan-reopen'),
                      onPressed: busy ? null : () => send({'action': 'reopen', 'id': plan.id}),
                      child: const Text('다시 열기'),
                    ),
                  if (plan.at case final at?)
                    TextButton(onPressed: busy ? null : () => openOrigin(context, at), child: const Text('원래 대화 보기')),
                  TextButton(
                    key: const ValueKey('plan-delete'),
                    style: TextButton.styleFrom(foregroundColor: p.danger),
                    onPressed: busy ? null : _delete,
                    child: const Text('지우기'),
                  ),
                ],
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.pop(context, false), child: const Text('닫기')),
        FilledButton(
          key: const ValueKey('plan-save'),
          onPressed: busy ? null : save,
          child: DialogActionLabel('저장', busy: busy),
        ),
      ],
    );
  }

  Future<void> _delete() async {
    final sure = await openDialog<bool>(
      context: context,
      builder: (ctx) => ModoriDialog(
        title: const Text('지울까요?'),
        content: const Text('기록까지 지워서 되돌릴 수 없어요. 끝난 일이라면 완료를 눌러 주세요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(key: const ValueKey('plan-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('지우기')),
        ],
      ),
    );
    if (sure == true && mounted) await send({'action': 'delete', 'id': plan!.id});
  }
}

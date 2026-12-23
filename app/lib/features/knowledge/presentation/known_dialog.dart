import 'package:flutter/material.dart';
import 'package:modori/core/assistant.dart';
import 'package:modori/core/network/repository.dart';
import 'package:modori/core/state/app_state.dart';
import 'package:modori/core/ui/dialog.dart';
import 'package:modori/core/ui/motion.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/chat/domain/conversations.dart' show Json;

/// Shows one thing that is known, to correct, end or delete it. True when it changed.
/// A [guess] is only corrected here, its page has the other answers.
Future<bool> editKnown(BuildContext context, Known item, {bool guess = false}) async =>
    await openDialog<bool>(
      context: context,
      builder: (_) => _KnownDialog(item: item, guess: guess),
    ) ??
    false;

/// Adds a fact about [person], one of [among] these fields.
Future<bool> addFact(BuildContext context, Person person, {List<String>? among}) async =>
    await openDialog<bool>(
      context: context,
      builder: (_) => _KnownDialog(person: person, among: among),
    ) ??
    false;

/// Adds somebody, or corrects the name and the relation of [person].
Future<bool> editPerson(BuildContext context, [Person? person]) async =>
    await openDialog<bool>(
      context: context,
      builder: (_) => _PersonDialog(person: person),
    ) ??
    false;

Future<bool> confirmDelete(BuildContext context, String what) async =>
    await openDialog<bool>(
      context: context,
      builder: (ctx) => ModoriDialog(
        title: Text('$what 지울까요?'),
        content: const Text('기억에서 완전히 지워서 되돌릴 수 없어요. 그 이야기를 나눈 대화는 채팅에 그대로 남아요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(key: const ValueKey('known-delete'), onPressed: () => Navigator.pop(ctx, true), child: const Text('지우기')),
        ],
      ),
    ) ??
    false;

/// Closes everything above the chat and goes to the message that said it.
void openOrigin(BuildContext context, ({String room, int seq}) at) {
  final app = readApp(context);
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  app.selectTab(AppTab.chat);
  app.chat.showMessage(at.room, at.seq);
}

/// Sends changes and says what went wrong.
mixin _Saving<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> send(Json change) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await (readApp(context).repository as KnowledgeApi).changeKnowledge(change);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = '저장하지 못했어요. 비밀번호, 주민등록번호, 카드 번호는 저장하지 않아요. 그런 내용이 아니라면 허브 연결을 확인해 주세요.';
      });
    }
  }

  Widget get problem => error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(error!, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.palette.danger)),
        );
}

class _KnownDialog extends StatefulWidget {
  const _KnownDialog({this.item, this.person, this.among, this.guess = false});
  final Known? item;
  final Person? person;
  final List<String>? among;
  final bool guess;

  @override
  State<_KnownDialog> createState() => _KnownDialogState();
}

class _KnownDialogState extends State<_KnownDialog> with _Saving {
  late final Known? item = widget.item;
  late String field = item?.field ?? widget.among?.first ?? 'likes';
  late final value = TextEditingController(
    text: item == null
        ? ''
        : item!.field == 'birthday'
        ? birthdayText(item!.text)
        : item!.text,
  );

  @override
  void dispose() {
    value.dispose();
    super.dispose();
  }

  void save() {
    var text = value.text.trim();
    if (text.isEmpty) return;
    if (field == 'birthday' && (item == null || item!.field == field)) {
      final date = birthdayValue(text);
      if (date == null) {
        setState(() => error = '1994년 3월 4일, 3월 4일, 음력 1960년 3월 4일처럼 적어 주세요.');
        return;
      }
      text = date;
    }
    final known = item;
    if (known == null) {
      send({'action': 'add', 'person': widget.person!.id, 'field': field, 'value': text});
    } else {
      send({'action': 'correct', 'id': known.id, 'value': text});
    }
  }

  @override
  Widget build(BuildContext context) {
    final known = item;
    final t = Theme.of(context).textTheme;
    final source = known == null
        ? null
        : [
            '${dayText(known.told)}에 ${known.said ? '알려 주셨어요.' : '${context.assistant.subject} 짐작했어요.'}',
            if (known.until != null) '${dayText(known.until!)}부터는 지난 일이에요.',
          ].join(' ');
    return ModoriDialog(
      form: true,
      title: Text(known?.label ?? (widget.person!.owner ? '나에 대해 추가' : '${widget.person!.name} 정보 추가')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (known == null) ...[
            LabeledInput(
              label: '종류',
              child: DropdownButtonFormField<String>(
                key: const ValueKey('known-field'),
                initialValue: field,
                isExpanded: true,
                items: [
                  for (final f in widget.among ?? fields.keys)
                    if (widget.person!.owner || f != 'name') DropdownMenuItem(value: f, child: Text(fieldName(f))),
                ],
                onChanged: busy ? null : (v) => setState(() => field = v!),
              ),
            ),
            const SizedBox(height: 14),
          ],
          LabeledInput(
            label: known == null ? '내용' : null,
            child: TextField(
              key: const ValueKey('known-value'),
              controller: value,
              enabled: !busy,
              autofocus: known == null,
              minLines: 1,
              maxLines: 5,
              maxLength: known != null && known.field == null ? 400 : 300,
              buildCounter: LabeledInput.counter,
              decoration: InputDecoration(hintText: field == 'birthday' ? '1994년 3월 4일' : null),
            ),
          ),
          problem,
          if (source != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(source, style: t.bodySmall),
            ),
          if (known != null && !widget.guess)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 4,
                children: [
                  if (known.at case final at?)
                    TextButton(onPressed: busy ? null : () => openOrigin(context, at), child: const Text('원래 대화 보기')),
                  if (known.until == null)
                    TextButton(
                      key: const ValueKey('known-end'),
                      onPressed: busy ? null : () => send({'action': 'end', 'id': known.id}),
                      child: const Text('이제 아니에요'),
                    ),
                  TextButton(
                    key: const ValueKey('known-remove'),
                    style: TextButton.styleFrom(foregroundColor: context.palette.danger),
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirmDelete(context, known.field == null ? '이 기억을' : '이 정보를')) {
                              await send({'action': 'delete', 'id': known.id});
                            }
                          },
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
          key: const ValueKey('known-save'),
          onPressed: busy ? null : save,
          child: DialogActionLabel('저장', busy: busy),
        ),
      ],
    );
  }
}

class _PersonDialog extends StatefulWidget {
  const _PersonDialog({this.person});
  final Person? person;

  @override
  State<_PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends State<_PersonDialog> with _Saving {
  late final name = TextEditingController(text: widget.person?.name), relation = TextEditingController(text: widget.person?.relation);

  @override
  void dispose() {
    name.dispose();
    relation.dispose();
    super.dispose();
  }

  void save() {
    if (name.text.trim().isEmpty) return;
    final person = widget.person;
    final who = relation.text.trim();
    send({
      if (person == null) 'action': 'add' else ...{'action': 'correct', 'id': person.id},
      'value': name.text.trim(),
      if (who.isNotEmpty || person != null) 'relation': who,
    });
  }

  @override
  Widget build(BuildContext context) => ModoriDialog(
    form: true,
    title: Text(widget.person == null ? '사람 추가' : '이름과 관계'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledInput(
          label: '이름',
          child: TextField(
            key: const ValueKey('person-name'),
            controller: name,
            enabled: !busy,
            autofocus: true,
            maxLength: 60,
            buildCounter: LabeledInput.counter,
          ),
        ),
        const SizedBox(height: 14),
        LabeledInput(
          label: '나와의 관계',
          child: TextField(
            key: const ValueKey('person-relation'),
            controller: relation,
            enabled: !busy,
            maxLength: 60,
            buildCounter: LabeledInput.counter,
            decoration: const InputDecoration(hintText: '동생, 회사 동료'),
            onSubmitted: (_) => save(),
          ),
        ),
        problem,
      ],
    ),
    actions: [
      TextButton(onPressed: busy ? null : () => Navigator.pop(context, false), child: const Text('닫기')),
      FilledButton(
        key: const ValueKey('person-save'),
        onPressed: busy ? null : save,
        child: DialogActionLabel('저장', busy: busy),
      ),
    ],
  );
}

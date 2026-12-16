import 'package:flutter/material.dart';
import 'package:modori/core/ui/theme.dart';
import 'package:modori/features/character/character_session.dart';
import 'package:modori/features/chat/presentation/character.dart';

extension GestureDescription on CharacterMood {
  (String, String) get description => switch (this) {
    CharacterMood.idle => ('대기', '다음 메시지를 기다릴 때'),
    CharacterMood.thinking => ('생각 중', '읽고 답을 준비할 때'),
    CharacterMood.answering => ('답하는 중', '답장을 보내는 동안'),
    CharacterMood.sleeping => ('잠자기', '5분간 조용할 때나 연결이 끊길 때'),
    CharacterMood.greeting => ('인사', '처음 대화를 열 때'),
    CharacterMood.happy => ('기쁨', '하트·좋아요·웃음을 달 때'),
    CharacterMood.surprised => ('놀람', '새 질문이 도착했을 때'),
    CharacterMood.celebrating => ('축하', '맡긴 작업이 끝났을 때'),
    CharacterMood.embarrassed => ('당황', '메시지 전송에 실패했을 때'),
    CharacterMood.waiting => ('기다림', '답변이나 승인을 기다릴 때'),
    CharacterMood.listening => ('귀 기울이기', '메시지를 입력할 때'),
    CharacterMood.supervising => ('감독', '맡긴 작업이 진행 중일 때'),
  };
}

/// Local preview only. Never send these selections to the live chat session.
class CharacterPreview extends StatefulWidget {
  const CharacterPreview({super.key, this.candidate});
  final CharacterRig? candidate;

  @override
  State<CharacterPreview> createState() => _CharacterPreviewState();
}

class _CharacterPreviewState extends State<CharacterPreview> {
  late CharacterMood mood = widget.candidate == null ? CharacterMood.idle : CharacterMood.greeting;
  int replay = 0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final (label, trigger) = mood.description;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.line),
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
              final columns = ((bounds.maxWidth + 6) / (92 * scale)).floor().clamp(1, 4);
              final width = (bounds.maxWidth - 6 * (columns - 1)) / columns;
              final size = (bounds.maxWidth * .36).clamp(84.0, 136.0);
              return Column(
                children: [
                  Row(
                    children: [
                      Character(mood, key: ValueKey(replay), size: size, preview: widget.candidate),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.candidate == null ? '상황별 동작' : '새 미리보기', style: text.bodySmall),
                              Text(label, style: text.titleMedium),
                              const SizedBox(height: 3),
                              Text(trigger, style: text.bodySmall?.copyWith(color: p.text)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final choice in CharacterMood.values)
                        SizedBox(
                          width: width,
                          child: Semantics(
                            selected: choice == mood,
                            child: TextButton(
                              key: ValueKey(choice),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                backgroundColor: choice == mood ? p.ink : p.botBubble,
                                foregroundColor: choice == mood ? p.onInk : p.text,
                                textStyle: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              onPressed: () => setState(() {
                                if (mood == choice) replay++;
                                mood = choice;
                              }),
                              child: Text(choice.description.$1, textAlign: TextAlign.center),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

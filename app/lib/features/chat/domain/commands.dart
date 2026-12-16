import 'conversations.dart' show Json;

abstract interface class CommandApi {
  Future<List<ChatCommand>> commands();
  Future<EngineStatus> engine();
}

class ChatCommand {
  const ChatCommand(this.group, this.command, this.label, this.description, {this.insert});
  final String group, command, label, description;
  final String? insert;
  bool get terminal => insert == null;
  bool get setting => terminal && (command.startsWith('/model ') || command.startsWith('/thinking '));

  static ChatCommand? parse(Json item) {
    if (item case {
      'group': String group,
      'command': String command,
      'label': String label,
      'description': String description,
      'action': String action,
    }) {
      if (!command.startsWith('/') || command.contains('\n') || command.trim() != command) return null;
      if (action == 'terminal') return ChatCommand(group, command, label, description);
      if (action == 'compose') {
        final insert = item['insert'] ?? command;
        if (insert is String) return ChatCommand(group, command, label, description, insert: insert);
      }
    }
    return null;
  }

  bool matches(String query) => [label, command, description].any((s) => s.toLowerCase().contains(query));
}

class EngineStatus {
  const EngineStatus({this.provider, this.model, this.thinking, this.actualModel});
  final String? provider, model, thinking, actualModel;

  static String name(String id) {
    final claude = RegExp(r'^claude-(opus|sonnet|haiku|fable)-(\d+)-(\d+)$').firstMatch(id);
    if (claude != null) {
      final family = claude[1]!;
      return '${family[0].toUpperCase()}${family.substring(1)} ${claude[2]}.${claude[3]}';
    }
    return id.replaceFirst(RegExp('^gpt-'), 'GPT-');
  }

  String get label {
    final level = switch (thinking) {
      'off' => '끔',
      'minimal' => '최소',
      'low' => '낮음',
      'medium' => '보통',
      'high' => '높음',
      'xhigh' => '매우 높음',
      'max' => '최대',
      _ => thinking,
    };
    return [if (model != null) name(model!), ?level].join(' · ');
  }

  String? get fallback {
    final actual = actualModel;
    if (actual == null || actual == '$provider/$model' || actual == model) return null;
    final id = actual.substring(actual.indexOf('/') + 1);
    return id == model ? actual : name(id);
  }
}

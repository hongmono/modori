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

  /// Called by its own name inside a message. The hub says only how a command is
  /// entered, not what it is: it groups the skills of the assistant under 스킬,
  /// and offers those of an extension with their own name as the text. Any other
  /// text to enter is a sentence that someone wrote on purpose.
  bool get skill => !terminal && (group == '스킬' || insert!.trim() == command);

  /// What choosing it enters.
  String get entry => skill ? '$command ' : insert ?? command;

  /// How well it answers a search: its name starts with it, contains it, or only the description does.
  int? rank(String query) {
    final names = [command.substring(1).toLowerCase(), label.toLowerCase()];
    if (names.any((n) => n.startsWith(query))) return 0;
    if (names.any((n) => n.contains(query))) return 1;
    return description.toLowerCase().contains(query) ? 2 : null;
  }
}

/// A file in a draft takes one position in its text.
const fileMarker = '\uFFFC';
final _gap = RegExp('[\\s$fileMarker]');

/// The `/word` the caret is in. [end] is after the caret when the word goes on there.
///
/// [alone] means the draft is nothing but this command, so that one that is sent
/// at once may be offered. [spaced] is a whole draft such as `/thinking high`.
typedef SlashWord = ({int start, int caret, int end, String query, bool alone, bool spaced});

SlashWord? slashWord(String text, int caret) {
  if (caret < 0 || caret > text.length) caret = text.length;
  final from = caret == 0 ? 0 : text.lastIndexOf(_gap, caret - 1) + 1;
  final next = text.indexOf(_gap, caret);
  final end = next < 0 ? text.length : next;
  if (caret > from && text[from] == '/' && !text.substring(from + 1, end).contains('/')) {
    return (
      start: from,
      caret: caret,
      end: end,
      query: text.substring(from + 1, caret).toLowerCase(),
      alone: from == 0 && end == text.length,
      spaced: false,
    );
  }
  if (!text.startsWith('/') || text.contains('\n') || text.contains(fileMarker) || caret == 0) return null;
  return (start: 0, caret: caret, end: text.length, query: text.substring(1).trim().toLowerCase(), alone: true, spaced: true);
}

/// Replaces only [at] with [command]. Returns the text and the caret behind what was entered.
(String, int) enterCommand(String text, SlashWord at, ChatCommand command) {
  final before = text.substring(0, at.start);
  // Behind the caret may be a word that was there before the slash.
  final word = text.substring(at.start, at.end).toLowerCase();
  var after = text.substring(command.command.toLowerCase().startsWith(word) ? at.end : at.caret);
  var entry = before.isEmpty ? command.entry : command.entry.trimLeft();
  if (after.startsWith(' ') && entry.endsWith(' ')) {
    after = after.substring(1);
  } else if (after.isNotEmpty && !after.startsWith(_gap) && !entry.endsWith(' ')) {
    entry += ' ';
  }
  return ('$before$entry$after', before.length + entry.length);
}

final _words = RegExp('(?<![^\\s$fileMarker])/[^\\s/$fileMarker]+(?![^\\s$fileMarker])');
bool mayNameSkill(String text) => text.contains('/') && _words.hasMatch(text);

/// Where [text] calls one of [names] exactly. Paths, addresses and unknown names stay text.
List<(int, int)> skillNames(String text, Set<String> names) => names.isEmpty || !text.contains('/')
    ? const []
    : [
        for (final m in _words.allMatches(text))
          if (names.contains(m[0])) (m.start, m.end),
      ];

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

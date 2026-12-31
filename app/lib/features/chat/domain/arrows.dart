final _marks = RegExp(r'(`{3,}|~{3,})[\s\S]*?(?:\1|$)|`[^`\n]*`|<->');

/// Shows `<->` as one arrow. The font joins only `->` and would leave the `<`
/// beside it. Code stays as written.
String withArrows(String text) => text.contains('<->') ? text.replaceAllMapped(_marks, (m) => m[0] == '<->' ? '↔' : m[0]!) : text;

import 'package:modori/features/chat/domain/conversations.dart' show Json;

/// What the assistant knows about its owner. The hub's knowledge.rs keeps it.
abstract interface class KnowledgeApi {
  /// With a [query] also the memories that hold it.
  Future<Knowledge> knowledge({String query = ''});

  /// A page of one of [memoryKinds], the latest first. `more` is the [skip] of the next.
  Future<({List<Known> items, int? more})> memoriesOf(String kind, {int skip = 0});
  Future<void> changeKnowledge(Json change);
}

/// A fact about somebody or a memory. A memory has no field.
class Known {
  Known(Json v)
    : id = v['id'],
      field = v['field'],
      text = v['value'] ?? v['text'],
      since = v['happened'] ?? v['since'],
      told = v['since'],
      until = v['until'],
      private = v['private'] == true,
      said = v['said'] == true,
      age = v['age'],
      name = v['name'],
      person = v['person'],
      at = v['at'] == null ? null : (room: v['at']['room'], seq: v['at']['seq']);
  final String id, text;

  /// The day it is about, and the day it was said.
  final String since, told;
  final String? field, until, name, person;

  /// Hidden until its owner asks for it.
  final bool private;

  /// The owner said it. Otherwise the assistant concluded it.
  final bool said;
  final int? age;
  final ({String room, int seq})? at;

  String get label => field == null ? '기억' : fieldName(field!);
  String get shown => field == 'birthday' ? '${birthdayText(text)}${age == null ? '' : ' (만 $age세)'}' : text;
}

class Person {
  Person(Json v) : id = v['id'], name = v['name'], relation = v['relation'], facts = [for (final f in v['facts']) Known(f)];
  final String id, name, relation;
  final List<Known> facts;
  bool get owner => id == 'owner';
  Iterable<Known> get now => facts.where((f) => f.until == null);
  Iterable<Known> get past => facts.where((f) => f.until != null);
}

class Knowledge {
  Knowledge(Json v)
    : me = Person(v['me']),
      people = [for (final p in v['people']) Person(p)],
      waiting = [for (final w in v['waiting']) Known(w)],
      memories = [for (final m in v['memories']) Known(m)],
      kinds = {for (final k in memoryKinds.keys) k: v['kinds']?[k] ?? 0};
  final Person me;
  final List<Person> people;

  /// What the assistant concluded. It waits for a yes.
  final List<Known> waiting;

  /// What the search found.
  final List<Known> memories;

  /// How many memories there are of each of [memoryKinds].
  final Map<String, int> kinds;
}

/// One drawer of what is known about the owner. [kind] puts those memories in it too.
typedef Category = ({String id, String name, List<String> fields, String? kind});

const categories = <Category>[
  (id: 'basic', name: '기본 정보', fields: ['name', 'birthday', 'job', 'workplace', 'address_form'], kind: null),
  (id: 'contact', name: '연락처와 장소', fields: ['phone', 'email', 'home_address', 'work_address', 'place'], kind: null),
  (id: 'taste', name: '취향', fields: ['likes', 'dislikes'], kind: 'preference'),
  (id: 'health', name: '건강', fields: ['allergy', 'health'], kind: null),
  (id: 'life', name: '생활', fields: ['daily_routine', 'device'], kind: null),
  (id: 'goals', name: '목표와 걱정', fields: ['goal', 'worry'], kind: null),
  // Also every field that the assistant made up itself.
  (id: 'other', name: '그 밖', fields: ['note'], kind: null),
];

Category categoryOf(String field) => categories.firstWhere((c) => c.fields.contains(field), orElse: () => categories.last);

/// The hub's kinds of memories.
const memoryKinds = {'event': '있었던 일', 'decision': '정한 것', 'preference': '취향', 'note': '메모'};

const fields = <String, String>{
  'name': '이름',
  'birthday': '생일',
  'job': '직업',
  'workplace': '직장',
  'address_form': '호칭',
  'phone': '전화번호',
  'email': '이메일',
  'home_address': '집 주소',
  'work_address': '직장 주소',
  'place': '자주 가는 곳',
  'likes': '좋아하는 것',
  'dislikes': '싫어하는 것',
  'allergy': '알레르기',
  'health': '건강',
  'daily_routine': '하루 일과',
  'device': '쓰는 기기',
  'goal': '목표',
  'worry': '걱정',
  'note': '메모',
};

String fieldName(String field) => fields[field] ?? field.replaceAll('_', ' ');

/// Known fields in the order above, the assistant's own ones after them.
int byField(Known a, Known b) {
  int at(Known f) {
    final i = fields.keys.toList().indexOf(f.field ?? '');
    return i < 0 ? fields.length : i;
  }

  return at(a).compareTo(at(b));
}

/// `1994-03-04`, `--03-04` without the year, `lunar:1960-03-04`.
String birthdayText(String value) {
  final m = RegExp(r'^(lunar:)?(?:(\d{4})-|--)(\d{2})-(\d{2})$').firstMatch(value);
  if (m == null) return value;
  return [if (m[1] != null) '음력', if (m[2] != null) '${m[2]}년', '${int.parse(m[3]!)}월', '${int.parse(m[4]!)}일'].join(' ');
}

/// Reads what people type, such as `1994년 3월 4일`, `3월 4일`, `음력 1960.3.4`. Null when it is no date.
String? birthdayValue(String text) {
  final m = RegExp(r'^\s*(음력)?\s*(?:(\d{4})\s*[년.\-/]\s*)?(\d{1,2})\s*[월.\-/]\s*(\d{1,2})\s*일?\.?\s*$').firstMatch(text);
  if (m == null) return null;
  final year = m[2], month = int.parse(m[3]!), day = int.parse(m[4]!);
  final lunar = m[1] != null;
  if (lunar) {
    // The hub keeps a lunar birthday only with its year.
    if (year == null || month < 1 || month > 12 || day < 1 || day > 30) return null;
  } else {
    final date = DateTime.utc(year == null ? 2000 : int.parse(year), month, day);
    if (date.month != month || date.day != day) return null;
  }
  String two(int v) => v.toString().padLeft(2, '0');
  return '${lunar ? 'lunar:' : ''}${year ?? '-'}-${two(month)}-${two(day)}';
}

/// `2026-12-22` as a day in words.
String dayText(String day) {
  final d = DateTime.tryParse(day);
  return d == null ? day : '${d.year}년 ${d.month}월 ${d.day}일';
}

String monthText(String day) {
  final d = DateTime.tryParse(day);
  return d == null ? day : '${d.year}년 ${d.month}월';
}

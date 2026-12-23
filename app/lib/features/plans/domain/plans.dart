import 'package:modori/features/chat/domain/conversations.dart' show Json;

/// Appointments and things to do. The hub's commitments.rs keeps them and rings.
abstract interface class PlansApi {
  Future<Plans> plans();
  Future<void> changePlan(Json change);
}

class Plans {
  Plans(Json v) : open = [for (final p in v['open']) Plan(p)], past = [for (final p in v['past']) Plan(p)];
  final List<Plan> open, past;
}

const repeats = {'': '되풀이 안 함', 'daily': '매일', 'weekdays': '평일마다', 'weekly': '매주', 'monthly': '매달', 'yearly': '매년'};

/// Reminders as minutes from the time, or from midnight on a day without one.
const timedReminders = {0: '정각', -10: '10분 전', -30: '30분 전', -60: '1시간 전', -1440: '하루 전'};
const dayReminders = {540: '그날 오전 9시', -180: '전날 오후 9시'};

class Plan {
  Plan(Json v)
    : id = v['id'],
      title = v['title'],
      appointment = v['kind'] == 'appointment',
      state = v['state'],
      due = v['due'] == null ? null : DateTime.parse(v['due']),
      allDay = v['due'] != null && !'${v['due']}'.contains('T'),
      repeat = v['repeat'],
      person = v['person'],
      place = v['place'],
      before = [...v['before']],
      rings = (v['remind'] as List).isNotEmpty,
      at = v['at'] == null ? null : (room: v['at']['room'], seq: v['at']['seq']);
  final String id, title, state;
  final bool appointment, allDay;

  /// By the clock on the wall of the hub's computer.
  final DateTime? due;
  final String? repeat, person, place;
  final List<int> before;

  /// A reminder is still to come.
  final bool rings;
  final ({String room, int seq})? at;

  bool late(DateTime now) => due != null && (allDay ? _day(due!).isBefore(_day(now)) : due!.isBefore(now));

  /// What the title does not say. [day] is left out under a heading that names it.
  String detail(DateTime now, {bool day = false}) => [
    if (due != null)
      if (day) allDay ? dayName(due!, now) : '${dayName(due!, now)} ${timeText(due!)}' else if (!allDay) timeText(due!),
    ?place,
    ?person,
    ?repeats[repeat],
  ].join(' · ');
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
int _days(DateTime a, DateTime b) => (_day(b).difference(_day(a)).inHours / 24).round();

String timeText(DateTime t) => '${t.hour < 12 ? '오전' : '오후'} ${(t.hour + 11) % 12 + 1}:${'${t.minute}'.padLeft(2, '0')}';
String dateText(DateTime t, DateTime now) => '${t.year == now.year ? '' : '${t.year}년 '}${t.month}월 ${t.day}일(${'월화수목금토일'[t.weekday - 1]})';
String dayName(DateTime t, DateTime now) => switch (_days(now, t)) {
  0 => '오늘',
  1 => '내일',
  -1 => '어제',
  _ => dateText(t, now),
};

/// The headings of the screen, in their order. Only the days of a later group are written on its rows.
List<({String title, bool days, List<Plan> plans})> grouped(List<Plan> open, DateTime now) {
  int place(Plan p) => p.due == null
      ? 5
      : p.late(now)
      ? 0
      : switch (_days(now, p.due!)) {
          0 => 1,
          1 => 2,
          < 7 => 3,
          _ => 4,
        };
  const titles = ['지난 것', '오늘', '내일', '일주일 안', '그 뒤', '날짜 없음'];
  return [
    for (final (i, title) in titles.indexed)
      if (open.where((p) => place(p) == i).toList() case final plans when plans.isNotEmpty)
        (title: title, days: i == 0 || i == 3 || i == 4, plans: plans),
  ];
}

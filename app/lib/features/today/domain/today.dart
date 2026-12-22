/// Something ahead in the owner's day, as the assistant wrote it down.
class TodayEvent {
  const TodayEvent({required this.title, required this.at, this.end, this.allDay = false, this.place, this.link});
  final String title;
  final DateTime at;
  final DateTime? end;
  final bool allDay;
  final String? place;
  final Uri? link;

  /// One without an end counts as an hour, or as its day.
  bool over(DateTime now) => !(end ?? at.add(allDay ? const Duration(days: 1) : const Duration(hours: 1))).isAfter(now);
}

/// A message elsewhere that the assistant found worth a look.
class MissedNotice {
  const MissedNotice({required this.title, required this.source, required this.at, this.text, this.link});
  final String title, source;
  final DateTime at;
  final String? text;
  final Uri? link;
}

class Today {
  const Today({this.events = const [], this.notices = const []});
  final List<TodayEvent> events;
  final List<MissedNotice> notices;

  factory Today.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) read) => [
      for (final row in json[key] as List? ?? const []) read(row as Map<String, dynamic>),
    ];
    DateTime? time(Object? value) => value == null ? null : DateTime.parse(value as String);
    Uri? link(Object? value) => value == null ? null : Uri.tryParse(value as String);
    return Today(
      events: list(
        'events',
        (e) => TodayEvent(
          title: e['title'],
          at: time(e['at'])!,
          end: time(e['end']),
          allDay: e['allDay'] == true,
          place: e['place'],
          link: link(e['link']),
        ),
      ),
      notices: list(
        'notices',
        (n) => MissedNotice(title: n['title'], source: n['source'], at: time(n['at'])!, text: n['text'], link: link(n['link'])),
      ),
    );
  }
}

abstract interface class TodayApi {
  /// Empty from a hub that does not know it yet.
  Future<Today> today();
}

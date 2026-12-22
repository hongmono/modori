// All times are shown in KST (UTC+9), regardless of the phone's timezone.
DateTime toKst(DateTime t) => t.toUtc().add(const Duration(hours: 9));

String _two(int n) => n.toString().padLeft(2, '0');

String kstStamp(DateTime t) {
  final k = toKst(t);
  return '${k.month}/${k.day} ${_two(k.hour)}:${_two(k.minute)}';
}

String relative(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return '방금';
  if (d.inMinutes < 60) return '${d.inMinutes}분 전';
  if (d.inHours < 24) return '${d.inHours}시간 전';
  if (d.inDays < 7) return '${d.inDays}일 전';
  return kstStamp(t);
}

/// List time: "방금", "7분", "3시간", "2일", then the date.
String relativeShort(DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return '방금';
  if (d.inMinutes < 60) return '${d.inMinutes}분';
  if (d.inHours < 24) return '${d.inHours}시간';
  if (d.inDays < 7) return '${d.inDays}일';
  final k = toKst(t);
  return '${k.month}/${k.day}';
}

String kstToday(DateTime now) {
  final k = toKst(now);
  const days = ['월', '화', '수', '목', '금', '토', '일'];
  return '${k.month}월 ${k.day}일 ${days[k.weekday - 1]}요일';
}

String kstTime(DateTime t) {
  final k = toKst(t);
  final h = k.hour % 12 == 0 ? 12 : k.hour % 12;
  return '${k.hour < 12 ? '오전' : '오후'} $h:${_two(k.minute)}';
}

/// A day at or after today: "오늘", "내일", then the date.
String kstDayAhead(DateTime t, DateTime now) {
  final a = toKst(t), b = toKst(now);
  final days = DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays;
  return switch (days) {
    <= 0 => '오늘',
    1 => '내일',
    _ => '${a.month}월 ${a.day}일',
  };
}

String kstDay(DateTime t, DateTime now) {
  final a = toKst(t), b = toKst(now);
  final days = DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  if (days == 0) return '오늘';
  if (days == 1) return '어제';
  return '${a.month}월 ${a.day}일';
}

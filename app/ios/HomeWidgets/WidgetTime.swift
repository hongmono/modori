import Foundation

func text(_ node: Json, _ key: String) -> String {
  switch node[key] {
  case nil, is NSNull: return ""
  case let value as String: return value
  case let value as NSNumber: return value.stringValue
  case let value?: return "\(value)"
  }
}

/// Event times: an ISO instant with an offset, or a plain date for an all-day event.
/// The same rules as HomeWidgetTime on Android.
enum WidgetTime {
  struct Moment {
    let at: Date
    let allDay: Bool
  }
  private static let calendar = Calendar.current
  private static let instant = try! NSRegularExpression(pattern: #"^\d{4}-\d\d-\d\dT\d\d:\d\d.*(Z|[+-]\d\d:\d\d)$"#)
  private static let date = try! NSRegularExpression(pattern: #"^\d{4}-\d\d-\d\d$"#)
  private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
    re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
  }
  private static let iso: [ISO8601DateFormatter] = ([[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]]
    as [ISO8601DateFormatter.Options]).map {
      let f = ISO8601DateFormatter()
      f.formatOptions = $0
      return f
    }
  /// Without seconds, which the ISO formatter does not take.
  private static let minutes: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mmXXXXX"
    return f
  }()

  static func parse(_ value: String) -> Moment? {
    if matches(date, value) {
      let parts = value.split(separator: "-").compactMap { Int($0) }
      guard parts.count == 3,
        let at = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
      else { return nil }
      return Moment(at: at, allDay: true)
    }
    guard matches(instant, value) else { return nil }
    for format in iso { if let at = format.date(from: value) { return Moment(at: at, allDay: false) } }
    return minutes.date(from: value).map { Moment(at: $0, allDay: false) }
  }

  static func day(_ at: Date, _ add: Int) -> Date {
    calendar.date(byAdding: .day, value: add, to: calendar.startOfDay(for: at)) ?? at
  }
  static func tomorrow(_ now: Date) -> Date { day(now, 1) }

  /// A row disappears at its end, its start when no end is given, or the end of an all-day date.
  static func end(_ row: Json) -> Date? {
    // Calendars give the day after the last one as the end of an all-day event.
    if let end = parse(text(row, "end")) { return end.at }
    guard let start = parse(text(row, "start")) else { return nil }
    return start.allDay ? day(start.at, 1) : start.at
  }
  static func today(_ row: Json, _ now: Date) -> Bool {
    guard let start = parse(text(row, "start")) else { return true }
    return start.at < tomorrow(now)
  }
  /// The nearest event with a clock time that has not started.
  static func next(_ rows: [Json], _ now: Date) -> (Json, Date)? {
    var best: (Json, Date)?
    for row in rows {
      guard let start = parse(text(row, "start")), !start.allDay, start.at > now else { continue }
      if best == nil || start.at < best!.1 { best = (row, start.at) }
    }
    return best
  }
  static func clock(_ at: Date) -> String {
    let c = calendar.dateComponents([.hour, .minute], from: at)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
  }
  static func label(_ row: Json, _ now: Date) -> String {
    guard let start = parse(text(row, "start")) else { return "" }
    if start.allDay { return "종일" }
    if start.at >= day(now, 0) && start.at < tomorrow(now) { return clock(start.at) }
    let c = calendar.dateComponents([.month, .day], from: start.at)
    return "\(c.month ?? 0)/\(c.day ?? 0) \(clock(start.at))"
  }
  /// Minutes in the last hour, ten-minute steps before that and days beyond one.
  static func left(_ at: Date, _ now: Date) -> String {
    let minutes = (Int64((at.timeIntervalSince(now) * 1000).rounded(.down)) + 59_999) / 60_000
    if minutes <= 1 { return "곧" }
    if minutes < 60 { return "\(minutes)분 뒤" }
    if minutes < 1440 {
      let up = (minutes + 9) / 10 * 10
      return "\(up / 60)시간" + (up % 60 == 0 ? "" : " \(up % 60)분") + " 뒤"
    }
    let days = (Int64(day(at, 0).timeIntervalSince(day(now, 0)) * 1000) + 43_200_000) / 86_400_000
    return "\(days)일 뒤"
  }
  /// The moment `left` changes next.
  static func nextLeft(_ at: Date, _ now: Date) -> Date {
    let ms = Int64((at.timeIntervalSince(now) * 1000).rounded(.down))
    let minutes = (ms + 59_999) / 60_000
    let step: Int64 = minutes <= 60 ? 60_000 : minutes < 1440 ? 600_000 : 3_600_000
    return at.addingTimeInterval(-Double((ms - 1) / step * step) / 1000)
  }
  static func stamp(_ at: Date, _ now: Date) -> String {
    if at >= day(now, 0) { return clock(at) }
    let c = calendar.dateComponents([.month, .day], from: at)
    return "\(c.month ?? 0)/\(c.day ?? 0) \(clock(at))"
  }
}

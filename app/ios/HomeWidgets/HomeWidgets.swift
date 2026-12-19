import AppIntents
import SwiftUI
import WidgetKit

// The iPhone home-screen widgets. Definitions live in the hub as JSON (docs/widgets.md) and this
// extension draws them, so a new widget needs no app update. It fetches the list itself, which
// on a phone goes through the Tailscale VPN like the notification service.

@main
struct HomeWidgetsBundle: WidgetBundle {
  var body: some Widget { HubHomeWidget() }
}

struct HubHomeWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "HubWidget", intent: ChooseWidget.self, provider: HubProvider()) { entry in
      HubEntryView(entry: entry)
    }
    .configurationDisplayName("홈 화면 위젯")
    .description("대화로 만든 위젯을 골라 올려요.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabled()
  }
}

// MARK: Choosing a widget

/// A widget in the hub's list. Adding one picks the first; editing the widget lists the rest.
struct HubWidgetEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "위젯"
  static let defaultQuery = HubWidgetQuery()
  let id: String
  let title: String
  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

  static func all() -> [HubWidgetEntity] {
    WidgetStore.list(WidgetStore.feed()).compactMap { w in
      (w["id"] as? String).map { HubWidgetEntity(id: $0, title: text(w, "title")) }
    }
  }
}

struct HubWidgetQuery: EntityQuery {
  func entities(for identifiers: [String]) async throws -> [HubWidgetEntity] {
    // A widget deleted on the hub keeps its name until another one is chosen.
    identifiers.map { id in HubWidgetEntity.all().first { $0.id == id } ?? HubWidgetEntity(id: id, title: "삭제된 위젯") }
  }
  func suggestedEntities() async throws -> [HubWidgetEntity] {
    await WidgetStore.fetch()
    return HubWidgetEntity.all()
  }
  func defaultResult() async -> HubWidgetEntity? {
    if WidgetStore.feed() == nil { await WidgetStore.fetch() }
    return HubWidgetEntity.all().first
  }
}

struct ChooseWidget: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "위젯 고르기"
  static let description = IntentDescription("대화로 만든 위젯 가운데 하나를 골라요.")
  @Parameter(title: "위젯") var widget: HubWidgetEntity?
}

// MARK: Taps

/// A Toggle or Button. It runs at once without asking, so definitions hold only actions that can be undone.
struct PressControl: AppIntent {
  static let title: LocalizedStringResource = "위젯 버튼"
  static let isDiscoverable = false
  @Parameter(title: "위젯") var widget: String
  @Parameter(title: "버튼") var control: String
  @Parameter(title: "동작") var action: String

  init() {}
  init(widget: String, control: String, action: String) {
    self.widget = widget
    self.control = control
    self.action = action
  }
  func perform() async throws -> some IntentResult {
    await WidgetStore.press(widget: widget, control: control, action: action)
    return .result()
  }
}

/// Tapping the offline note, or a control that is still busy.
struct RefreshWidgets: AppIntent {
  static let title: LocalizedStringResource = "위젯 새로 고치기"
  static let isDiscoverable = false
  func perform() async throws -> some IntentResult {
    await WidgetStore.refresh(ask: false)
    return .result()
  }
}

// MARK: Timeline

struct HubEntry: TimelineEntry {
  let date: Date
  /// Nil until one is chosen.
  let id: String?
}

struct HubProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> HubEntry { HubEntry(date: Date(), id: nil) }

  func snapshot(for configuration: ChooseWidget, in context: Context) async -> HubEntry {
    if WidgetStore.feed() == nil { await WidgetStore.fetch() }
    return HubEntry(date: Date(), id: configuration.widget?.id ?? HubWidgetEntity.all().first?.id)
  }

  /// Fetches once, then lays out every moment when the content changes by itself: a countdown
  /// step, an event passing, the day ending or a tap result expiring. Those cost no refresh.
  func timeline(for configuration: ChooseWidget, in context: Context) async -> Timeline<HubEntry> {
    let ok = await WidgetStore.refresh(ask: WidgetStore.shouldAsk)
    let now = Date()
    let id = configuration.widget?.id
    var entries = [HubEntry(date: now, id: id)]
    var at = now
    while entries.count < 120, let next = Self.nextChange(id, after: at), next < now.addingTimeInterval(6 * 3600) {
      entries.append(HubEntry(date: next, id: id))
      at = next
    }
    // Android checks every 15 minutes. Offline it comes back 1, 2, 4, then 8 minutes apart.
    let failures = WidgetStore.failures
    var wait: TimeInterval = ok || failures == 0 ? 15 * 60 : 60 * pow(2, Double(min(failures - 1, 3)))
    // A command under way is followed closely. WidgetKit allows extra reloads after a tap.
    if WidgetStore.waiting(id) { wait = 30 }
    return Timeline(entries: entries, policy: .after(now.addingTimeInterval(wait)))
  }

  /// When saved content changes by itself, after `now`. The same moments as Android's nextChange.
  static func nextChange(_ id: String?, after now: Date) -> Date? {
    var times = [WidgetTime.tomorrow(now)]
    guard let id else { return times.first }
    let fetched = WidgetStore.fetched ?? now
    for node in WidgetStore.components(WidgetStore.find(WidgetStore.feed(), id)) {
      for row in node["items"] as? [Json] ?? [] {
        if let start = WidgetTime.parse(text(row, "start")) { times.append(start.at) }
        if let end = WidgetTime.end(row) { times.append(end) }
      }
      if text(node, "component") == "Countdown" {
        let at: Date? =
          node["items"] != nil
          ? WidgetTime.next(node["items"] as? [Json] ?? [], now)?.1
          : WidgetTime.parse(text(node, "value")).map(\.at).flatMap { $0 > now ? $0 : nil }
        if let at { times.append(WidgetTime.nextLeft(at, now)) }
      }
      if ["pending", "failed"].contains(text(node, "state")) {
        times.append(fetched.addingTimeInterval(WidgetStore.failedSeconds))
      }
    }
    times += WidgetStore.tapEnds(id)
    return times.filter { $0 > now }.min()
  }
}

// MARK: Drawing

struct HubEntryView: View {
  let entry: HubEntry
  @Environment(\.colorScheme) private var scheme
  @Environment(\.displayScale) private var displayScale
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let feed = WidgetStore.feed()
    let widget = WidgetStore.find(feed, entry.id)
    let style = widget?["style"] as? Json ?? [:]
    let look = WidgetLook.of(style, dark: scheme == .dark)
    GeometryReader { box in
      if let widget {
        content(widget, style: style, look: look, size: box.size)
      } else {
        message(feed: feed, look: look)
      }
    }
    // A see-through style cannot show the wallpaper on iOS, so it uses the card of its text color.
    .containerBackground(for: .widget) { look.card }
  }

  private func content(_ widget: Json, style: Json, look: WidgetLook, size: CGSize) -> some View {
    let tone = style["text"] as? String ?? "auto"
    let dark = tone == "light" || tone != "dark" && scheme == .dark
    let picture = WidgetArt.pick(widget, size).flatMap {
      WidgetArt.image($0, size: size, scale: min(displayScale, 3), dark: dark)
    }
    let offline = WidgetStore.offline
    let note: String? =
      offline
      ? "\(WidgetTime.stamp(WidgetStore.fetched ?? entry.date, entry.date)) 기준 · 연결 안 됨"
      : widget["stale"] as? Bool == true ? "이전 값이에요" : nil
    return HubWidgetView(
      widget: widget, size: size, now: entry.date, note: note, dim: offline, art: picture, look: look,
      scale: fontScale(typeSize))
  }

  private func message(feed: Json?, look: WidgetLook) -> some View {
    let lines: [String] =
      if WidgetStore.base.isEmpty {
        ["앱에서 서버에 연결해 주세요"]
      } else if feed == nil {
        [WidgetStore.offline ? "서버에 연결하지 못했어요" : "불러오는 중이에요"]
      } else if entry.id == nil {
        WidgetStore.list(feed).isEmpty ? ["새 위젯은 채팅에서 만들어 달라고 말해 주세요"] : ["위젯을 골라 주세요"]
      } else {
        ["삭제된 위젯이에요", "길게 눌러 다른 위젯을 골라 주세요"]
      }
    return VStack(spacing: 4) {
      ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
        Text(line).font(.system(size: i == 0 ? 15 : 13)).foregroundStyle(i == 0 ? look.text : look.accent)
          .multilineTextAlignment(.center)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
